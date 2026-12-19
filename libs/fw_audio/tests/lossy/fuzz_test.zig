//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1685: Native Zig 0.17 `std.testing.fuzz` harnesses and deterministic
//! seeded PRNG mutation rounds covering Ogg/Opus, MP3/ID3/Xing/VBRI, and
//! MP4/M4B/AAC-LC parsers and decoders. Verifies zero panics, zero OOB reads,
//! zero integer overflows, and bounded outputs on arbitrary inputs.

const std = @import("std");
const testing = std.testing;
const lossy = @import("lossy");
const vec = @import("real_vectors.zig");
const fuzz_corpus = @import("fuzz_corpus.zig");

comptime {
    _ = fuzz_corpus;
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
