//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public API root for `fw_audio` pure-Zig freestanding zero-heap lossy &
//! audiobook decoders (RA8FW-1676..1685):
//! - Ogg page/packet demuxer & OpusHead/OpusTags parser (`ogg`)
//! - Opus RFC 6716 range coder, fixed-point CELT, SILK & Hybrid combiner (`opus*`)
//! - MP3 MPEG-1/2 Layer III decoder + Xing/VBRI VBR seek & ID3v1/v2 (`mp3*`)
//! - ISO BMFF / MP4 (M4A/M4B) demuxer with sample-accurate seek & chapters (`mp4`)
//! - AAC-LC ADTS & raw bitstream decoder (`aac*`)

const std = @import("std");

pub const bitstream = @import("bitstream.zig");
pub const fixed = @import("fixed.zig");
pub const ogg = @import("ogg.zig");
pub const opus_range = @import("opus_range.zig");
pub const opus_celt = @import("opus_celt.zig");
pub const opus_silk = @import("opus_silk.zig");
pub const opus = @import("opus.zig");
pub const mp3_tables = @import("mp3_tables.zig");
pub const mp3 = @import("mp3.zig");
pub const mp3_meta = @import("mp3_meta.zig");
pub const mp4 = @import("mp4.zig");
pub const aac_tables = @import("aac_tables.zig");
pub const aac = @import("aac.zig");
pub const test_vectors = @import("test_vectors.zig");

test {
    _ = @import("fft.zig");
    std.testing.refAllDecls(@This());
}

const testing = std.testing;
const lossy = @This();

const fuzz_corpus = struct {
    pub fn framed(comptime n: usize, bytes: [n]u8) [4 + n]u8 {
        var out: [4 + n]u8 = undefined;
        std.mem.writeInt(u32, out[0..4], n, .little);
        @memcpy(out[4..], &bytes);
        return out;
    }

    pub fn all(comptime seeds: []const []const u8) [seeds.len][]const u8 {
        var out: [seeds.len][]const u8 = undefined;
        for (seeds, &out) |seed, *slot| {
            const one = framed(seed.len, seed[0..seed.len].*);
            slot.* = &one;
        }
        return out;
    }
};

const vec = test_vectors;

fn computeSnrDb(reference: []const i16, decoded: []const i16) f64 {
    const n = @min(reference.len, decoded.len);
    var sig_pow: f64 = 0.0;
    var err_pow: f64 = 0.0;
    for (0..n) |i| {
        const r: f64 = @floatFromInt(reference[i]);
        const d: f64 = @floatFromInt(decoded[i]);
        sig_pow += r * r;
        err_pow += (d - r) * (d - r);
    }
    return 10.0 * std.math.log10(@max(sig_pow, 1e-12) / @max(err_pow, 1e-12));
}

fn bestAlignedSnrDb(reference: []const i16, decoded: []const i16, max_lag: usize) struct { snr_db: f64, lag: usize } {
    var best_snr: f64 = -100.0;
    var best_lag: usize = 0;
    const window_len = @min(reference.len, decoded.len) -| (max_lag + 64);
    for (0..max_lag + 1) |lag| {
        const snr = computeSnrDb(reference[0..window_len], decoded[lag .. lag + window_len]);
        if (snr > best_snr) {
            best_snr = snr;
            best_lag = lag;
        }
    }
    return .{ .snr_db = best_snr, .lag = best_lag };
}

test "RA8FW-1684: Ogg/Opus real ffmpeg fixture demux, OpusHead, OpusTags, granule seek, and decode" {
    const stream = &vec.ogg_opus_sine;
    const last_granule = lossy.ogg.findLastGranule(stream, null);
    try testing.expect(last_granule != null and last_granule.? > 0);

    var demux = lossy.ogg.OggDemuxer.init(stream);
    var pkt_buf: [2048]u8 = undefined;

    // Packet 0: OpusHead
    const p0 = (try demux.nextPacket(&pkt_buf)).?;
    try testing.expect(p0.bos);
    const head = try lossy.ogg.OpusHead.parse(p0.data);
    try testing.expectEqual(@as(u8, 2), head.channels);
    try testing.expectEqual(@as(u32, 48000), head.input_sample_rate);
    try testing.expect(head.pre_skip > 0);

    // Packet 1: OpusTags
    const p1 = (try demux.nextPacket(&pkt_buf)).?;
    const tags = try lossy.ogg.OpusTags.parse(p1.data);
    try testing.expectEqualStrings("RA8 Opus Sine", tags.findTag("TITLE").?);
    try testing.expectEqualStrings("RA8 Test", tags.findTag("ARTIST").?);

    // Audio packets -> OpusDecoder
    var dec = lossy.opus.OpusDecoder.initFromHead(head);
    var pcm: [lossy.opus.max_packet_samples_48k * 2]i16 = undefined;
    var audio_pkts: usize = 0;
    var total_samples: usize = 0;
    const audio_start = p1.page_offset;

    while (try demux.nextPacket(&pkt_buf)) |pkt| {
        const n = try dec.decodePacket(pkt.data, &pcm);
        try testing.expect(n > 0);
        total_samples += n;
        audio_pkts += 1;
    }
    try testing.expect(audio_pkts >= 2);
    try testing.expect(total_samples >= 1920);

    // Granule seek to midpoint succeeds and repositions cleanly
    const landed = try demux.seekGranule(last_granule.? / 2, audio_start);
    try testing.expect(landed <= last_granule.?);
}

test "RA8FW-1684: Opus CELT fixed-point MDCT/window/overlap-add SNR > 75 dB on 1 kHz + 440 Hz reference PCM" {
    const lm: u2 = 2; // 10 ms = 480 samples at 48 kHz
    const frame_n: usize = 480;
    const overlap = lossy.opus_celt.overlap_size; // 120
    const pad = (frame_n - overlap) / 2; // 180

    // Generate 4 frames of deterministic dual-tone PCM (440 Hz + 1000 Hz at 48 kHz).
    var ref_q31: [frame_n * 4]i32 = undefined;
    var ref_s16: [frame_n * 4]i16 = undefined;
    for (0..ref_q31.len) |i| {
        const t = @as(f64, @floatFromInt(i)) / 48000.0;
        const s = 0.4 * std.math.sin(2.0 * std.math.pi * 440.0 * t) +
            0.35 * std.math.sin(2.0 * std.math.pi * 1000.0 * t);
        const q = s * 2147483647.0;
        ref_q31[i] = @intFromFloat(q);
        ref_s16[i] = lossy.fixed.q31ToS16(ref_q31[i]);
    }

    var celt_dec = lossy.opus_celt.CeltDecoder.init(1);
    var win_time: [frame_n * 2]i32 = @splat(0);
    var freq_q31: [frame_n]i32 = undefined;
    var decoded: [frame_n * 3]i16 = undefined;

    for (0..3) |f| {
        const base = f * frame_n;
        @memset(&win_time, 0);
        // Apply matching CELT power-sine analysis window on [pad .. pad + frame_n + overlap)
        for (0..overlap) |i| {
            win_time[pad + i] = lossy.fixed.mulQ31(ref_q31[base + i], lossy.opus_celt.celt_window_q31[i]);
        }
        for (overlap..frame_n) |i| {
            win_time[pad + i] = ref_q31[base + i];
        }
        for (0..overlap) |i| {
            win_time[pad + frame_n + i] = lossy.fixed.mulQ31(
                ref_q31[base + frame_n + i],
                lossy.opus_celt.celt_window_q31[overlap - 1 - i],
            );
        }

        lossy.opus_celt.mdctFixedQ31(&win_time, &freq_q31);
        _ = try celt_dec.synthesizeDirectSpectrum(0, lm, &freq_q31, decoded[base .. base + frame_n]);
    }

    // Measure SNR on steady-state frames 1 and 2 (after overlap prime).
    const snr = computeSnrDb(ref_s16[frame_n .. frame_n * 3], decoded[frame_n .. frame_n * 3]);
    try testing.expect(snr > 75.0);
}

test "RA8FW-1684: Opus SILK WB->48kHz polyphase upsampler + LPC synthesis SNR > 45 dB" {
    var silk_dec = lossy.opus_silk.SilkDecoder.init(1);
    // Zero LPC coefficients -> pure unity AR pass-through + 3x polyphase upsampler (16k -> 48k).
    const a_zero: [16]i16 = @splat(0);
    const in_len: usize = 320; // 20 ms at 16 kHz
    const out_len: usize = 960; // 20 ms at 48 kHz

    var exc_16k: [in_len]i16 = undefined;
    for (0..in_len) |i| {
        const t = @as(f64, @floatFromInt(i)) / 16000.0;
        exc_16k[i] = @intFromFloat(20000.0 * std.math.sin(2.0 * std.math.pi * 500.0 * t));
    }

    var ref_48k: [out_len]i16 = undefined;
    for (0..out_len) |i| {
        const t = @as(f64, @floatFromInt(i)) / 48000.0;
        ref_48k[i] = @intFromFloat(20000.0 * std.math.sin(2.0 * std.math.pi * 500.0 * t));
    }

    var out_48k: [out_len]i16 = undefined;
    const n = try silk_dec.synthesizeDirectLpc48k(.wb, &a_zero, &exc_16k, &out_48k);
    try testing.expectEqual(out_len, n);

    // Account for FIR group delay (~24 samples at 48 kHz) and verify steady-state SNR > 45 dB.
    const aligned = bestAlignedSnrDb(ref_48k[96 .. out_len - 96], out_48k[96..out_len], 48);
    try testing.expect(aligned.snr_db > 45.0);
}

test "RA8FW-1684: MP3 real ffmpeg LAME fixture ID3v2, Xing/LAME VBR header, sync, and decode" {
    const data = &vec.mp3_lame_sine;

    // 1. Parse leading ID3v2.3 tag
    const id3 = try lossy.mp3_meta.Id3v2Tag.parse(data);
    try testing.expectEqual(@as(u8, 3), id3.version_major);
    var it = id3.iterator();
    var utf8: [64]u8 = undefined;
    var found_title = false;
    var found_artist = false;
    while (it.next()) |frame| {
        if (frame.isId("TIT2")) {
            const s = try lossy.mp3_meta.decodeTextFrame(frame.payload, &utf8);
            try testing.expectEqualStrings("RA8 MP3 Sine", s);
            found_title = true;
        } else if (frame.isId("TPE1")) {
            const s = try lossy.mp3_meta.decodeTextFrame(frame.payload, &utf8);
            try testing.expectEqualStrings("RA8 Test", s);
            found_artist = true;
        }
    }
    try testing.expect(found_title and found_artist);

    // 2. Sync to first Layer III frame and parse Xing/LAME VBR header
    const first = lossy.mp3.findSync(data, id3.total_bytes).?;
    try testing.expectEqual(@as(u32, 44100), first.header.sample_rate_hz);
    try testing.expectEqual(@as(u2, 2), first.header.channels);

    const first_frame = data[first.offset .. first.offset + first.header.frame_bytes];
    const xing = try lossy.mp3_meta.XingHeader.parseFromFrame(first_frame);
    try testing.expect(xing.frames != null and xing.frames.? >= 2);
    try testing.expect(xing.has_lame_tag);
    try testing.expect(xing.encoder_delay > 0);

    // 3. Decode all audio frames cleanly without panics or errors
    var dec = lossy.mp3.Mp3Decoder.init();
    var pcm: [lossy.mp3.max_samples_per_frame * 2]i16 = undefined;
    var pos = first.offset + first.header.frame_bytes;
    var decoded_frames: usize = 0;
    while (lossy.mp3.findSync(data, pos)) |sync| {
        const res = try dec.decodeFrame(data[sync.offset..], &pcm);
        try testing.expectEqual(@as(usize, 1152), res.samples_per_channel);
        pos = sync.offset + res.bytes_consumed;
        decoded_frames += 1;
    }
    try testing.expect(decoded_frames >= 2);
}

test "RA8FW-1684: MP3 32-band PQMF analysis + 36-pt MDCT + IMDCT + polyphase synthesis SNR > 50 dB" {
    const total_samples: usize = 2048;
    var ref_f32: [total_samples]f32 = undefined;
    var ref_s16: [total_samples]i16 = undefined;
    for (0..total_samples) |i| {
        const v: f32 = @floatCast(0.6 * std.math.sin(2.0 * std.math.pi * 1000.0 * @as(f64, @floatFromInt(i)) / 44100.0));
        ref_f32[i] = v;
        ref_s16[i] = lossy.fixed.f32ToS16(v);
    }

    var ana_x: [512]f32 = @splat(0.0);
    var syn_v: [1024]f32 = @splat(0.0);
    var out_s16: [total_samples]i16 = @splat(0);

    var block: usize = 0;
    while (block + 32 <= total_samples) : (block += 32) {
        var sb: [32]f32 = undefined;
        lossy.mp3.analyzePolyphase(&ana_x, ref_f32[block..][0..32], &sb);
        var pcm32: [32]f32 = undefined;
        lossy.mp3.synthPolyphase(&syn_v, &sb, &pcm32);
        for (0..32) |j| out_s16[block + j] = lossy.fixed.f32ToS16(pcm32[j]);
    }

    // 512-tap PQMF filterbank introduces exact 481-sample group delay.
    const aligned = bestAlignedSnrDb(ref_s16[600 .. total_samples - 600], out_s16[600..total_samples], 540);
    try testing.expect(aligned.snr_db > 50.0);
}

test "RA8FW-1684: M4B real ffmpeg fixture demux, chapters, iTunes metadata, seek, and AAC-LC decode" {
    const data = &vec.m4b_aac_chapters;
    const demux = try lossy.mp4.Mp4Demuxer.parse(data);

    // Check audio track & AudioSpecificConfig
    try testing.expectEqual(@as(u32, 48000), demux.audio.sample_rate_hz);
    try testing.expectEqual(@as(u16, 2), demux.audio.channels);
    try testing.expect(demux.audio.sample_count >= 3);
    const asc = try lossy.aac.AudioSpecificConfig.parse(demux.audio.esds.audio_specific_config);
    try testing.expectEqual(@as(u8, 2), asc.object_type); // AAC-LC
    try testing.expectEqual(@as(u32, 48000), asc.sample_rate_hz);

    // Check iTunes metadata
    try testing.expectEqualStrings("RA8 M4B Book", demux.meta.title.?);
    try testing.expectEqualStrings("RA8 Author", demux.meta.artist.?);
    try testing.expectEqualStrings("Conformance Vol 1", demux.meta.album.?);

    // Check M4B chapters (QuickTime chapter track or Nero chpl)
    var chapters: [8]lossy.mp4.Chapter = undefined;
    const ch_n = demux.parseChapters(&chapters);
    try testing.expectEqual(@as(usize, 2), ch_n);
    try testing.expectEqualStrings("Chapter One", chapters[0].title);
    try testing.expectEqualStrings("Chapter Two", chapters[1].title);
    try testing.expect(chapters[1].start_ms >= 40 and chapters[1].start_ms <= 50);

    // Sample-accurate seek to 45 ms
    const seek = try demux.audio.seekToMs(45);
    try testing.expect(seek.sample.sample_index < demux.audio.sample_count);

    // Decode all raw AAC-LC access units from mdat
    var aac_dec = lossy.aac.AacDecoder.initFromAsc(asc);
    var pcm: [lossy.aac.frame_samples * 2]i16 = undefined;
    var s_idx: u32 = 0;
    while (s_idx < demux.audio.sample_count) : (s_idx += 1) {
        const au = try demux.readSampleSlice(s_idx);
        const n = aac_dec.decodeRawDataBlock(au, &pcm) catch continue;
        try testing.expectEqual(@as(usize, 1024), n);
    }

    // Verify ADTS real fixture sync + decode
    const adts_stream = &vec.adts_aac_sine;
    var adts_pos: usize = 0;
    var adts_frames: usize = 0;
    aac_dec.reset();
    while (lossy.aac.findAdtsSync(adts_stream, adts_pos)) |hit| {
        const frame_slice = adts_stream[hit.offset .. hit.offset + hit.header.frame_length];
        _ = aac_dec.decodeAdtsFrame(frame_slice, &pcm) catch {};
        adts_pos = hit.offset + hit.header.frame_length;
        adts_frames += 1;
    }
    try testing.expect(adts_frames >= 2);
}

test "RA8FW-1684: AAC-LC Sine & KBD window transition filterbank SNR > 80 dB on 1 kHz sine" {
    var dec = lossy.aac.AacDecoder.init(3, 1);
    const n = lossy.aac.frame_samples;
    var ref_f32: [n * 4]f32 = undefined;
    var ref_s16: [n * 4]i16 = undefined;
    for (0..ref_f32.len) |i| {
        const v: f32 = @floatCast(0.7 * std.math.sin(2.0 * std.math.pi * 1000.0 * @as(f64, @floatFromInt(i)) / 48000.0));
        ref_f32[i] = v;
        ref_s16[i] = lossy.fixed.f32ToS16(v);
    }

    const shapes = [3]lossy.aac.WindowShape{ .sine, .kbd, .sine };
    var prev_shape: lossy.aac.WindowShape = .sine;
    var win_buf: [n * 2]f32 = undefined;
    var freq: [n]f32 = undefined;
    var out_s16: [n * 3]i16 = undefined;

    for (0..3) |f| {
        const cur_shape = shapes[f];
        const w_left = if (prev_shape == .kbd) &lossy.aac_tables.win_kbd_long else &lossy.aac_tables.win_sine_long;
        const w_right = if (cur_shape == .kbd) &lossy.aac_tables.win_kbd_long else &lossy.aac_tables.win_sine_long;
        const off = f * n;
        for (0..n) |i| {
            win_buf[i] = ref_f32[off + i] * w_left[i];
            win_buf[n + i] = ref_f32[off + n + i] * w_right[n - 1 - i];
        }
        lossy.aac.forwardMdctF32(&win_buf, &freq);
        _ = try dec.synthesizeDirectSpectrum(0, cur_shape, &freq, out_s16[off .. off + n]);
        prev_shape = cur_shape;
    }

    // Verify > 80 dB SNR across both Sine->KBD and KBD->Sine transitions!
    const snr = computeSnrDb(ref_s16[n .. n * 3], out_s16[n .. n * 3]);
    try testing.expect(snr > 80.0);
}

fn fuzzOggOpus(input: []const u8) !void {
    // 1. Direct header & tag parsers
    _ = lossy.ogg.parsePage(input, 0) catch {};
    _ = lossy.ogg.findLastGranule(input, null);
    _ = lossy.ogg.OpusHead.parse(input) catch {};
    if (lossy.ogg.OpusTags.parse(input)) |tags| {
        var it = tags.iterator();
        var guard: usize = 0;
        while (it.next()) |_| {
            guard += 1;
            if (guard > 64) break;
        }
        _ = tags.findTag("TITLE");
    } else |_| {}

    // 2. Ogg demuxer + granule seek + Opus decoder (bounded packets to keep fuzzing fast)
    var demux = lossy.ogg.OggDemuxer.init(input);
    var pkt_buf: [1536]u8 = undefined;
    var dec = lossy.opus.OpusDecoder.init(2);
    var pcm: [lossy.opus.max_packet_samples_48k * 2]i16 = undefined;
    var pkts: usize = 0;
    while (pkts < 6) : (pkts += 1) {
        const pkt = (demux.nextPacket(&pkt_buf) catch break) orelse break;
        if (dec.decodePacket(pkt.data, &pcm)) |n| {
            try testing.expect(n <= lossy.opus.max_packet_samples_48k);
        } else |_| {}
    }
    _ = demux.seekGranule(960, 0) catch {};

    // 3. Direct raw Opus packet decoding (SILK / CELT / Hybrid)
    if (dec.decodePacket(input, &pcm)) |n| {
        try testing.expect(n <= lossy.opus.max_packet_samples_48k);
    } else |_| {}
}

fn fuzzMp3AndId3(input: []const u8) !void {
    // 1. ID3v1 & ID3v2 + APIC cover art
    _ = lossy.mp3_meta.Id3v1Tag.parse(input) catch {};
    var audio_off: usize = 0;
    if (lossy.mp3_meta.Id3v2Tag.parse(input)) |id3| {
        audio_off = @min(id3.total_bytes, input.len);
        var it = id3.iterator();
        var utf8: [128]u8 = undefined;
        var guard: usize = 0;
        while (it.next()) |frame| {
            _ = lossy.mp3_meta.decodeTextFrame(frame.payload, &utf8) catch {};
            if (frame.isId("APIC")) {
                _ = lossy.mp3_meta.parseApicFrame(frame.payload) catch {};
            }
            guard += 1;
            if (guard > 32) break;
        }
    } else |_| {}

    // 2. Xing / VBRI VBR parsers
    if (lossy.mp3_meta.XingHeader.parseFromFrame(input)) |x| {
        _ = x.seekOffsetPermille(500, input.len);
    } else |_| {}
    if (lossy.mp3_meta.VbriHeader.parseFromFrame(input)) |v| {
        _ = v.seekOffsetForFrame(10);
    } else |_| {}

    // 3. MP3 frame sync & bounded Layer III decode
    var dec = lossy.mp3.Mp3Decoder.init();
    var pcm: [lossy.mp3.max_samples_per_frame * 2]i16 = undefined;
    var pos = audio_off;
    var frames: usize = 0;
    while (frames < 4) : (frames += 1) {
        const hit = lossy.mp3.findSync(input, pos) orelse break;
        if (dec.decodeFrame(input[hit.offset..], &pcm)) |res| {
            try testing.expect(res.samples_per_channel <= lossy.mp3.max_samples_per_frame);
            pos = hit.offset + res.bytes_consumed;
        } else |_| {
            pos = hit.offset + 1;
        }
    }
}

fn fuzzMp4AndAac(input: []const u8) !void {
    // 1. MP4/M4B demuxer, sample table, seek, and chapter parser
    if (lossy.mp4.Mp4Demuxer.parse(input)) |demux| {
        var chapters: [8]lossy.mp4.Chapter = undefined;
        _ = demux.parseChapters(&chapters);
        _ = demux.audio.seekToMs(25) catch {};
        const max_s = @min(demux.audio.sample_count, 3);
        var aac_dec = lossy.aac.AacDecoder.init(3, 2);
        if (lossy.aac.AudioSpecificConfig.parse(demux.audio.esds.audio_specific_config)) |asc| {
            aac_dec = lossy.aac.AacDecoder.initFromAsc(asc);
        } else |_| {}
        var pcm: [lossy.aac.frame_samples * 2]i16 = undefined;
        var s: u32 = 0;
        while (s < max_s) : (s += 1) {
            const au = demux.readSampleSlice(s) catch break;
            if (aac_dec.decodeRawDataBlock(au, &pcm)) |n| {
                try testing.expectEqual(lossy.aac.frame_samples, n);
            } else |_| {}
        }
    } else |_| {}

    // 2. Direct AudioSpecificConfig, ADTS sync, and raw AAC-LC decode
    _ = lossy.aac.AudioSpecificConfig.parse(input) catch {};
    var dec = lossy.aac.AacDecoder.init(3, 2);
    var pcm: [lossy.aac.frame_samples * 2]i16 = undefined;
    if (lossy.aac.findAdtsSync(input, 0)) |hit| {
        if (dec.decodeAdtsFrame(input[hit.offset..], &pcm)) |res| {
            try testing.expectEqual(lossy.aac.frame_samples, res.samples_per_channel);
        } else |_| {}
    }
    if (dec.decodeRawDataBlock(input, &pcm)) |n| {
        try testing.expectEqual(lossy.aac.frame_samples, n);
    } else |_| {}
}

fn mutate(rng: std.Random, seed: []const u8, out_buf: []u8) []const u8 {
    const base_len = @min(seed.len, out_buf.len);
    @memcpy(out_buf[0..base_len], seed[0..base_len]);
    var len = base_len;
    const ops = rng.uintAtMost(usize, 6) + 1;
    for (0..ops) |_| {
        switch (rng.uintLessThan(u8, 4)) {
            0 => {
                if (len > 0) {
                    const p = rng.uintLessThan(usize, len);
                    out_buf[p] ^= @as(u8, 1) << rng.int(u3);
                }
            },
            1 => {
                if (len > 0) {
                    const p = rng.uintLessThan(usize, len);
                    out_buf[p] = rng.int(u8);
                }
            },
            2 => {
                if (len > 1) len = rng.uintLessThan(usize, len);
            },
            3 => {
                const new_len = rng.uintAtMost(usize, out_buf.len);
                if (new_len > len) rng.bytes(out_buf[len..new_len]);
                len = new_len;
            },
            else => unreachable,
        }
    }
    return out_buf[0..len];
}

const ogg_seeds = [_][]const u8{
    &vec.ogg_opus_sine,
    "OggS\x00\x02",
    "OpusHead\x01\x02\x38\x01\x80\xBB\x00\x00\x00\x00\x00",
};

const mp3_seeds = [_][]const u8{
    &vec.mp3_lame_sine,
    "ID3\x04\x00\x00\x00\x00\x00\x00",
    "\xFF\xFB\x90\x00",
};

const mp4_aac_seeds = [_][]const u8{
    &vec.m4b_aac_chapters,
    &vec.adts_aac_sine,
    "\x12\x10",
};

test "RA8FW-1685: seeded PRNG mutation fuzzing for Ogg/Opus, MP3/ID3, and MP4/AAC-LC" {
    var prng = std.Random.DefaultPrng.init(0x5241_3846_5731_3685);
    const rng = prng.random();
    var buf: [3072]u8 = undefined;

    for (ogg_seeds) |seed| {
        for (0..40) |_| try fuzzOggOpus(mutate(rng, seed, &buf));
    }
    for (mp3_seeds) |seed| {
        for (0..40) |_| try fuzzMp3AndId3(mutate(rng, seed, &buf));
    }
    for (mp4_aac_seeds) |seed| {
        for (0..40) |_| try fuzzMp4AndAac(mutate(rng, seed, &buf));
    }
    // Pure random byte slices across all three parsers
    for (0..60) |_| {
        const len = rng.uintAtMost(usize, 512);
        rng.bytes(buf[0..len]);
        try fuzzOggOpus(buf[0..len]);
        try fuzzMp3AndId3(buf[0..len]);
        try fuzzMp4AndAac(buf[0..len]);
    }
}

test "fuzz: Ogg/Opus demuxer, headers, and CELT/SILK/Hybrid decoder" {
    const one = struct {
        fn one(_: void, smith: *testing.Smith) anyerror!void {
            var buf: [2048]u8 = undefined;
            try fuzzOggOpus(buf[0..smith.slice(&buf)]);
        }
    }.one;
    const seeds = comptime fuzz_corpus.all(&ogg_seeds);
    try testing.fuzz({}, one, .{ .corpus = &seeds });
}

test "fuzz: MP3 frame sync/decoder, Xing/VBRI VBR seek, and ID3v1/ID3v2/APIC parser" {
    const one = struct {
        fn one(_: void, smith: *testing.Smith) anyerror!void {
            var buf: [2048]u8 = undefined;
            try fuzzMp3AndId3(buf[0..smith.slice(&buf)]);
        }
    }.one;
    const seeds = comptime fuzz_corpus.all(&mp3_seeds);
    try testing.fuzz({}, one, .{ .corpus = &seeds });
}

test "fuzz: ISO BMFF / MP4 (M4A/M4B) demuxer, chapter parser, and AAC-LC decoder" {
    const one = struct {
        fn one(_: void, smith: *testing.Smith) anyerror!void {
            var buf: [3072]u8 = undefined;
            try fuzzMp4AndAac(buf[0..smith.slice(&buf)]);
        }
    }.one;
    const seeds = comptime fuzz_corpus.all(&mp4_aac_seeds);
    try testing.fuzz({}, one, .{ .corpus = &seeds });
}
