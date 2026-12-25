//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for Phase 3 modules (`decoder`, `metadata`, `recorder`):
//! - Synthetic WAV/PCM (16/24/32-bit int + 32-bit float, JUNK skip, exact seek)
//! - Synthetic DSF & DFF DSD64..512 header parsing and DoP v1.1 marker framing
//! - Synthetic ID3v2.3/2.4 and FLAC STREAMINFO/VORBIS_COMMENT/PICTURE offsets
//! - Single-file CUE sheet parser and UTF-8-safe bounded truncation
//! - TLV320ADC5120 AudioRecorder capture -> RIFF/WAVE -> WavDecoder round-trip

const std = @import("std");
const audio = @import("fw_os_audio");
const dec = audio.decoder;
const meta = audio.metadata;
const rec = audio.recorder;

fn buildSyntheticWav(
    out: []u8,
    format_tag: u16,
    channels: u16,
    sample_rate: u32,
    bits_per_sample: u16,
    with_junk: bool,
    payload: []const u8,
) []const u8 {
    var pos: usize = 0;
    @memcpy(out[pos..][0..4], "RIFF");
    pos += 8; // Placeholder for RIFF size
    @memcpy(out[pos..][0..4], "WAVE");
    pos += 4;

    if (with_junk) {
        @memcpy(out[pos..][0..4], "JUNK");
        std.mem.writeInt(u32, out[pos + 4 ..][0..4], 6, .little);
        @memset(out[pos + 8 ..][0..6], 0xAA);
        pos += 14;
    }

    const block_align: u16 = channels * (bits_per_sample / 8);
    const byte_rate: u32 = sample_rate * block_align;
    @memcpy(out[pos..][0..4], "fmt ");
    std.mem.writeInt(u32, out[pos + 4 ..][0..4], 16, .little);
    std.mem.writeInt(u16, out[pos + 8 ..][0..2], format_tag, .little);
    std.mem.writeInt(u16, out[pos + 10 ..][0..2], channels, .little);
    std.mem.writeInt(u32, out[pos + 12 ..][0..4], sample_rate, .little);
    std.mem.writeInt(u32, out[pos + 16 ..][0..4], byte_rate, .little);
    std.mem.writeInt(u16, out[pos + 20 ..][0..2], block_align, .little);
    std.mem.writeInt(u16, out[pos + 22 ..][0..2], bits_per_sample, .little);
    pos += 24;

    @memcpy(out[pos..][0..4], "data");
    std.mem.writeInt(u32, out[pos + 4 ..][0..4], @intCast(payload.len), .little);
    pos += 8;
    @memcpy(out[pos..][0..payload.len], payload);
    pos += payload.len;

    std.mem.writeInt(u32, out[4..8], @intCast(pos - 8), .little);
    return out[0..pos];
}

test "WavDecoder decodes 16/24/32-bit int and 32-bit float with JUNK skip and exact seek" {
    var wav_buf: [512]u8 = undefined;

    // 1. 16-bit stereo PCM with preceding JUNK chunk
    var pcm16: [16]u8 = undefined;
    std.mem.writeInt(i16, pcm16[0..2], 16384, .little); // +0.5
    std.mem.writeInt(i16, pcm16[2..4], -16384, .little); // -0.5
    std.mem.writeInt(i16, pcm16[4..6], 8192, .little); // +0.25
    std.mem.writeInt(i16, pcm16[6..8], -8192, .little); // -0.25
    std.mem.writeInt(i16, pcm16[8..10], 0, .little);
    std.mem.writeInt(i16, pcm16[10..12], 32767, .little);
    std.mem.writeInt(i16, pcm16[12..14], -32768, .little);
    std.mem.writeInt(i16, pcm16[14..16], 4096, .little);

    const bytes16 = buildSyntheticWav(&wav_buf, 1, 2, 48_000, 16, true, &pcm16);
    var r16 = dec.SliceByteReader.init(bytes16);
    var d16 = try dec.WavDecoder.open(r16.reader());
    try std.testing.expectEqual(@as(u32, 48_000), d16.info().sample_rate_hz);
    try std.testing.expectEqual(@as(u8, 16), d16.info().bit_depth);
    try std.testing.expectEqual(@as(u64, 4), d16.info().total_frames);

    var frames: [4][2]f64 = undefined;
    const res16 = d16.readFrames(&frames);
    try std.testing.expectEqual(@as(usize, 4), res16.frames_read);
    try std.testing.expect(res16.end_of_track);
    try std.testing.expectApproxEqAbs(@as(f64, 0.5), frames[0][0], 1e-4);
    try std.testing.expectApproxEqAbs(@as(f64, -0.5), frames[0][1], 1e-4);
    try std.testing.expectApproxEqAbs(@as(f64, 0.25), frames[1][0], 1e-4);

    // Sample-accurate seek to frame 2
    try std.testing.expect(d16.seekFrame(2));
    var seek_out: [2][2]f64 = undefined;
    const res_seek = d16.readFrames(&seek_out);
    try std.testing.expectEqual(@as(usize, 2), res_seek.frames_read);
    try std.testing.expectApproxEqAbs(@as(f64, 0.0), seek_out[0][0], 1e-4);
    try std.testing.expectApproxEqAbs(@as(f64, -1.0), seek_out[1][0], 1e-4);

    // 2. 32-bit IEEE float mono (duplicated to stereo)
    var f32_pay: [8]u8 = undefined;
    std.mem.writeInt(u32, f32_pay[0..4], @bitCast(@as(f32, 0.75)), .little);
    std.mem.writeInt(u32, f32_pay[4..8], @bitCast(@as(f32, -0.25)), .little);
    const bytes_f32 = buildSyntheticWav(&wav_buf, 3, 1, 96_000, 32, false, &f32_pay);
    var rf = dec.SliceByteReader.init(bytes_f32);
    var df = try dec.WavDecoder.open(rf.reader());
    try std.testing.expectEqual(@as(u8, 32), df.info().bit_depth);
    try std.testing.expectEqual(@as(u8, 1), df.info().channels);
    var f_out: [2][2]f64 = undefined;
    _ = df.readFrames(&f_out);
    try std.testing.expectApproxEqAbs(@as(f64, 0.75), f_out[0][0], 1e-6);
    try std.testing.expectApproxEqAbs(@as(f64, 0.75), f_out[0][1], 1e-6);
    try std.testing.expectApproxEqAbs(@as(f64, -0.25), f_out[1][0], 1e-6);

    // 3. 32-bit int stereo
    var i32_pay: [8]u8 = undefined;
    std.mem.writeInt(i32, i32_pay[0..4], 1_073_741_824, .little); // +0.5
    std.mem.writeInt(i32, i32_pay[4..8], -536_870_912, .little); // -0.25
    const bytes_i32 = buildSyntheticWav(&wav_buf, 1, 2, 192_000, 32, false, &i32_pay);
    var r32 = dec.SliceByteReader.init(bytes_i32);
    var d32 = try dec.WavDecoder.open(r32.reader());
    var i32_out: [1][2]f64 = undefined;
    _ = d32.readFrames(&i32_out);
    try std.testing.expectApproxEqAbs(@as(f64, 0.5), i32_out[0][0], 1e-6);
    try std.testing.expectApproxEqAbs(@as(f64, -0.25), i32_out[0][1], 1e-6);
}

test "DsdDecoder parses DSF DSD64 + DFF DSD128 and frames alternating 0x05/0xFA DoP v1.1" {
    // Build synthetic DSF (DSD64, stereo, LSB-first, block_size = 4 bytes/ch -> 2 DoP frames)
    var dsf: [28 + 52 + 12 + 8]u8 = @splat(0);
    // DSD chunk (28 bytes)
    @memcpy(dsf[0..4], "DSD ");
    std.mem.writeInt(u64, dsf[4..12], 28, .little);
    std.mem.writeInt(u64, dsf[12..20], dsf.len, .little);
    // fmt chunk (52 bytes @ offset 28)
    @memcpy(dsf[28..32], "fmt ");
    std.mem.writeInt(u64, dsf[32..40], 52, .little);
    std.mem.writeInt(u32, dsf[40..44], 1, .little); // format_version
    std.mem.writeInt(u32, dsf[44..48], 0, .little); // format_id (DSD raw)
    std.mem.writeInt(u32, dsf[48..52], 2, .little); // channel_type (stereo)
    std.mem.writeInt(u32, dsf[52..56], 2, .little); // channel_num
    std.mem.writeInt(u32, dsf[56..60], 2_822_400, .little); // DSD64
    std.mem.writeInt(u32, dsf[60..64], 1, .little); // LSB-first
    std.mem.writeInt(u64, dsf[64..72], 32, .little); // 32 DSD bit-samples = 2 DoP frames
    std.mem.writeInt(u32, dsf[72..76], 4, .little); // block_size_per_ch
    // data chunk (12 + 8 bytes @ offset 80)
    @memcpy(dsf[80..84], "data");
    std.mem.writeInt(u64, dsf[84..92], 20, .little);
    // Left channel 4 bytes (LSB-first: 0x80 -> bitReverse = 0x01, 0x01 -> 0x80)
    dsf[92] = 0x80;
    dsf[93] = 0x01;
    dsf[94] = 0xF0;
    dsf[95] = 0x0F;
    // Right channel 4 bytes
    dsf[96] = 0xAA;
    dsf[97] = 0x55;
    dsf[98] = 0xFF;
    dsf[99] = 0x00;

    var r_dsf = dec.SliceByteReader.init(&dsf);
    var d_dsf = try dec.DsdDecoder.open(r_dsf.reader());
    try std.testing.expectEqual(dec.DsdContainer.dsf, d_dsf.container);
    try std.testing.expectEqual(dec.DsdRate.dsd64, d_dsf.dsd_rate);
    try std.testing.expectEqual(@as(u32, 176_400), d_dsf.info().dop_carrier_rate_hz);
    try std.testing.expect(d_dsf.info().is_dsd);

    var dop_words: [2][2]i32 = undefined;
    try std.testing.expectEqual(@as(usize, 2), d_dsf.readDopFrames24(&dop_words));
    // Verify DoP v1.1 markers alternate 0x05 -> 0xFA and bits were reversed from LSB-first!
    try std.testing.expectEqual(@as(u8, 0x05), dec.dopWordMarker(dop_words[0][0]));
    try std.testing.expectEqual(@as(u8, 0x05), dec.dopWordMarker(dop_words[0][1]));
    try std.testing.expectEqual(@as(u8, 0xFA), dec.dopWordMarker(dop_words[1][0]));
    try std.testing.expectEqual(@as(u8, 0xFA), dec.dopWordMarker(dop_words[1][1]));
    try std.testing.expectEqual(dec.packDopWord(0x05, 0x01, 0x80), dop_words[0][0]);
    try std.testing.expectEqual(dec.packDopWord(0xFA, 0x0F, 0xF0), dop_words[1][0]);

    // Build synthetic DFF (DSDIFF, DSD128, stereo, MSB-first, interleaved L0 R0 L1 R1)
    var dff: [128]u8 = @splat(0);
    var p: usize = 0;
    @memcpy(dff[p..][0..4], "FRM8");
    p += 12;
    @memcpy(dff[p..][0..4], "DSD ");
    p += 4;
    // PROP chunk
    const prop_start = p;
    @memcpy(dff[p..][0..4], "PROP");
    p += 12;
    @memcpy(dff[p..][0..4], "SND ");
    p += 4;
    // FS subchunk
    @memcpy(dff[p..][0..4], "FS  ");
    std.mem.writeInt(u64, dff[p + 4 ..][0..8], 4, .big);
    std.mem.writeInt(u32, dff[p + 12 ..][0..4], 5_644_800, .big); // DSD128
    p += 16;
    // CHNL subchunk
    @memcpy(dff[p..][0..4], "CHNL");
    std.mem.writeInt(u64, dff[p + 4 ..][0..8], 2, .big);
    std.mem.writeInt(u16, dff[p + 12 ..][0..2], 2, .big);
    p += 14;
    // CMPR subchunk
    @memcpy(dff[p..][0..4], "CMPR");
    std.mem.writeInt(u64, dff[p + 4 ..][0..8], 4, .big);
    @memcpy(dff[p + 12 ..][0..4], "DSD ");
    p += 16;
    std.mem.writeInt(u64, dff[prop_start + 4 ..][0..8], p - (prop_start + 12), .big);
    // DSD data chunk (8 bytes = 2 stereo DoP frames)
    @memcpy(dff[p..][0..4], "DSD ");
    std.mem.writeInt(u64, dff[p + 4 ..][0..8], 8, .big);
    p += 12;
    const dsd_bytes = [_]u8{ 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88 };
    @memcpy(dff[p..][0..8], &dsd_bytes);
    p += 8;
    std.mem.writeInt(u64, dff[4..12], p - 12, .big);

    var r_dff = dec.SliceByteReader.init(dff[0..p]);
    var d_dff = try dec.DsdDecoder.open(r_dff.reader());
    try std.testing.expectEqual(dec.DsdContainer.dff, d_dff.container);
    try std.testing.expectEqual(dec.DsdRate.dsd128, d_dff.dsd_rate);
    try std.testing.expectEqual(@as(u32, 352_800), d_dff.info().dop_carrier_rate_hz);

    var dff_dop: [2][2]i32 = undefined;
    try std.testing.expectEqual(@as(usize, 2), d_dff.readDopFrames24(&dff_dop));
    try std.testing.expectEqual(dec.packDopWord(0x05, 0x11, 0x33), dff_dop[0][0]);
    try std.testing.expectEqual(dec.packDopWord(0x05, 0x22, 0x44), dff_dop[0][1]);
    try std.testing.expectEqual(dec.packDopWord(0xFA, 0x55, 0x77), dff_dop[1][0]);
    try std.testing.expectEqual(dec.packDopWord(0xFA, 0x66, 0x88), dff_dop[1][1]);
}

fn writeSynchsafe32(dst: *[4]u8, val: u32) void {
    dst[0] = @intCast((val >> 21) & 0x7F);
    dst[1] = @intCast((val >> 14) & 0x7F);
    dst[2] = @intCast((val >> 7) & 0x7F);
    dst[3] = @intCast(val & 0x7F);
}

fn appendId3Frame(buf: []u8, pos: *usize, major: u8, id: *const [4]u8, payload: []const u8) void {
    @memcpy(buf[pos.*..][0..4], id);
    if (major == 4) {
        writeSynchsafe32(buf[pos.* + 4 ..][0..4], @intCast(payload.len));
    } else {
        std.mem.writeInt(u32, buf[pos.* + 4 ..][0..4], @intCast(payload.len), .big);
    }
    buf[pos.* + 8] = 0;
    buf[pos.* + 9] = 0;
    @memcpy(buf[pos.* + 10 ..][0..payload.len], payload);
    pos.* += 10 + payload.len;
}

test "parseId3v2 extracts ID3v2.4 tags, ReplayGain, and zero-copy APIC cover offset" {
    var tag: [512]u8 = @splat(0);
    @memcpy(tag[0..3], "ID3");
    tag[3] = 4; // ID3v2.4
    tag[4] = 0;
    tag[5] = 0;

    var pos: usize = 10;
    appendId3Frame(&tag, &pos, 4, "TIT2", "\x03So What");
    appendId3Frame(&tag, &pos, 4, "TPE1", "\x03Miles Davis");
    appendId3Frame(&tag, &pos, 4, "TALB", "\x03Kind of Blue");
    appendId3Frame(&tag, &pos, 4, "TRCK", "\x0301/05");
    appendId3Frame(&tag, &pos, 4, "TDRC", "\x031959");
    appendId3Frame(&tag, &pos, 4, "TXXX", "\x03REPLAYGAIN_TRACK_GAIN\x00-4.5 dB");

    // APIC frame: enc=0, "image/jpeg\0", pic_type=3, desc="cover\0", fake 12-byte JPEG payload
    const apic_hdr = "\x00image/jpeg\x00\x03cover\x00";
    const fake_jpg = "\xFF\xD8\xFF\xE0JPEG_PAYLOAD";
    var apic_full: [apic_hdr.len + fake_jpg.len]u8 = undefined;
    @memcpy(apic_full[0..apic_hdr.len], apic_hdr);
    @memcpy(apic_full[apic_hdr.len..], fake_jpg);
    const expected_jpg_offset = pos + 10 + apic_hdr.len;
    appendId3Frame(&tag, &pos, 4, "APIC", &apic_full);

    writeSynchsafe32(tag[6..10], @intCast(pos - 10));

    var r = dec.SliceByteReader.init(tag[0..pos]);
    var out: meta.TrackMetadata = .{};
    const end_off = try meta.parseId3v2(r.reader(), &out);

    try std.testing.expectEqual(@as(u64, pos), end_off);
    try std.testing.expectEqualStrings("So What", out.title.slice());
    try std.testing.expectEqualStrings("Miles Davis", out.artist.slice());
    try std.testing.expectEqualStrings("Kind of Blue", out.album.slice());
    try std.testing.expectEqual(@as(u16, 1), out.track_number);
    try std.testing.expectEqual(@as(u16, 1959), out.year);
    try std.testing.expectEqual(@as(i16, -45), out.replaygain_track_tenth_db);

    try std.testing.expect(out.cover_art.present);
    try std.testing.expectEqualStrings("image/jpeg", out.cover_art.mime.slice());
    try std.testing.expectEqual(@as(u64, expected_jpg_offset), out.cover_art.offset);
    try std.testing.expectEqual(@as(u32, fake_jpg.len), out.cover_art.length);
    try std.testing.expectEqualStrings(fake_jpg, tag[out.cover_art.offset..][0..out.cover_art.length]);
}

test "parseFlacMetadata extracts STREAMINFO, VORBIS_COMMENT, and zero-copy PICTURE offset" {
    var flac: [512]u8 = @splat(0);
    var p: usize = 0;
    @memcpy(flac[p..][0..4], "fLaC");
    p += 4;

    // Block 0: STREAMINFO (34 bytes): 96000 Hz, 2 ch, 24-bit, 960000 samples (10_000 ms)
    flac[p] = 0; // not last, type=0
    flac[p + 1] = 0;
    flac[p + 2] = 0;
    flac[p + 3] = 34;
    p += 4;
    const sr: u32 = 96_000;
    const ch_m1: u8 = 1; // 2 ch
    const bps_m1: u8 = 23; // 24-bit
    const total_samples: u64 = 960_000;
    flac[p + 10] = @intCast((sr >> 12) & 0xFF);
    flac[p + 11] = @intCast((sr >> 4) & 0xFF);
    flac[p + 12] = @intCast(((sr & 0x0F) << 4) | (ch_m1 << 1) | ((bps_m1 >> 4) & 0x01));
    flac[p + 13] = @intCast(((bps_m1 & 0x0F) << 4) | @as(u8, @intCast((total_samples >> 32) & 0x0F)));
    std.mem.writeInt(u32, flac[p + 14 ..][0..4], @truncate(total_samples), .big);
    p += 34;

    // Block 4: VORBIS_COMMENT
    var vc: [128]u8 = undefined;
    var vp: usize = 0;
    std.mem.writeInt(u32, vc[vp..][0..4], 3, .little);
    @memcpy(vc[vp + 4 ..][0..3], "RA8");
    vp += 7;
    std.mem.writeInt(u32, vc[vp..][0..4], 3, .little);
    vp += 4;
    const comments = [_][]const u8{
        "TITLE=Blue in Green",
        "ARTIST=Miles Davis",
        "REPLAYGAIN_ALBUM_GAIN=-3.2 dB",
    };
    for (comments) |c| {
        std.mem.writeInt(u32, vc[vp..][0..4], @intCast(c.len), .little);
        @memcpy(vc[vp + 4 ..][0..c.len], c);
        vp += 4 + c.len;
    }
    flac[p] = 4; // not last, type=4
    flac[p + 1] = 0;
    flac[p + 2] = 0;
    flac[p + 3] = @intCast(vp);
    p += 4;
    @memcpy(flac[p..][0..vp], vc[0..vp]);
    p += vp;

    // Block 6: PICTURE (last=1, type=6)
    const mime = "image/png";
    const fake_png = "\x89PNG_IMAGE_BYTES";
    var pic: [64]u8 = @splat(0);
    var pp: usize = 0;
    std.mem.writeInt(u32, pic[pp..][0..4], 3, .big); // Front cover
    std.mem.writeInt(u32, pic[pp + 4 ..][0..4], mime.len, .big);
    pp += 8;
    @memcpy(pic[pp..][0..mime.len], mime);
    pp += mime.len;
    std.mem.writeInt(u32, pic[pp..][0..4], 0, .big); // desc_len = 0
    pp += 4 + 16; // skip width/height/depth/colors
    std.mem.writeInt(u32, pic[pp..][0..4], fake_png.len, .big);
    pp += 4;
    const rel_png_off = pp;
    @memcpy(pic[pp..][0..fake_png.len], fake_png);
    pp += fake_png.len;

    flac[p] = 0x80 | 6; // last=1, type=6
    flac[p + 1] = 0;
    flac[p + 2] = 0;
    flac[p + 3] = @intCast(pp);
    p += 4;
    const expected_png_off = p + rel_png_off;
    @memcpy(flac[p..][0..pp], pic[0..pp]);
    p += pp;

    var r = dec.SliceByteReader.init(flac[0..p]);
    var out: meta.TrackMetadata = .{};
    const audio_start = try meta.parseFlacMetadata(r.reader(), &out);

    try std.testing.expectEqual(@as(u64, p), audio_start);
    try std.testing.expectEqual(@as(u32, 96_000), out.sample_rate_hz);
    try std.testing.expectEqual(@as(u8, 24), out.bit_depth);
    try std.testing.expectEqual(@as(u8, 2), out.channels);
    try std.testing.expectEqual(@as(u32, 10_000), out.duration_ms);
    try std.testing.expectEqualStrings("Blue in Green", out.title.slice());
    try std.testing.expectEqualStrings("Miles Davis", out.artist.slice());
    try std.testing.expectEqual(@as(i16, -32), out.replaygain_album_tenth_db);
    try std.testing.expect(out.cover_art.present);
    try std.testing.expectEqualStrings("image/png", out.cover_art.mime.slice());
    try std.testing.expectEqual(@as(u64, expected_png_off), out.cover_art.offset);
    try std.testing.expectEqualStrings(fake_png, flac[out.cover_art.offset..][0..out.cover_art.length]);
}

test "parseCueSheet extracts multi-track spans and FixedUtf8 truncates on codepoint bounds" {
    const cue_text =
        \\PERFORMER "Miles Davis"
        \\TITLE "Kind of Blue"
        \\FILE "kind_of_blue.flac" WAVE
        \\  TRACK 01 AUDIO
        \\    TITLE "So What"
        \\    INDEX 01 00:00:00
        \\  TRACK 02 AUDIO
        \\    TITLE "Freddie Freeloader"
        \\    INDEX 01 09:22:30
        \\  TRACK 03 AUDIO
        \\    TITLE "Blue in Green"
        \\    PERFORMER "Miles Davis Quartet"
        \\    INDEX 01 19:08:00
    ;

    const sheet = try meta.parseCueSheet(cue_text, 1_500_000);
    try std.testing.expectEqual(@as(u16, 3), sheet.count);
    try std.testing.expectEqualStrings("Kind of Blue", sheet.album_title.slice());
    try std.testing.expectEqualStrings("kind_of_blue.flac", sheet.file_name.slice());

    // 09:22:30 = (9*60 + 22)*1000 + (30*1000)/75 = 562_400 ms
    try std.testing.expectEqual(@as(u32, 0), sheet.tracks[0].start_ms);
    try std.testing.expectEqual(@as(u32, 562_400), sheet.tracks[0].end_ms);
    try std.testing.expectEqual(@as(u32, 562_400), sheet.tracks[1].start_ms);
    try std.testing.expectEqual(@as(u32, 1_148_000), sheet.tracks[1].end_ms);
    try std.testing.expectEqual(@as(u32, 1_148_000), sheet.tracks[2].start_ms);
    try std.testing.expectEqual(@as(u32, 1_500_000), sheet.tracks[2].end_ms);

    const qt2 = sheet.toQueueTrack(2, 100, 1_500_000, 96_000, 24, .flac).?;
    try std.testing.expectEqual(@as(u32, 102), qt2.track_id);
    try std.testing.expectEqualStrings("Blue in Green", qt2.title());
    try std.testing.expectEqualStrings("Miles Davis Quartet", qt2.artist());
    try std.testing.expectEqual(@as(u32, 352_000), qt2.effectiveDurationMs());

    // UTF-8-safe truncation: 3-byte codepoint (e.g. U+3042) must never be split!
    var small: meta.FixedUtf8(5) = .{};
    // "ab" (2 bytes) + 3-byte char + 3-byte char = 8 bytes -> cap 5 keeps "ab" + 1st 3-byte char
    small.setUtf8("ab\xe3\x81\x82\xe3\x81\x84");
    try std.testing.expectEqual(@as(usize, 5), small.slice().len);
    try std.testing.expect(std.unicode.utf8ValidateSlice(small.slice()));

    // Cap 4 cannot fit the 3-byte char after "ab", so it truncates cleanly to "ab" (2 bytes)
    var tiny: meta.FixedUtf8(4) = .{};
    tiny.setUtf8("ab\xe3\x81\x82");
    try std.testing.expectEqualStrings("ab", tiny.slice());
    try std.testing.expect(std.unicode.utf8ValidateSlice(tiny.slice()));
}

test "AudioRecorder capture -> RIFF/WAVE header patch -> WavDecoder sample-exact round-trip" {
    var wav_storage: [4096]u8 = @splat(0);
    var sw = rec.SliceByteWriter.init(&wav_storage);
    var recorder_inst: rec.AudioRecorder = .{};

    try recorder_inst.start(sw.writer(), .{
        .sample_rate_hz = 48_000,
        .channels = 2,
        .bit_depth = 24,
    });

    // Push 128 stereo 24-bit ADC frames including one clipped peak sample
    var adc_frames: [128][2]i32 = undefined;
    for (&adc_frames, 0..) |*f, i| {
        const l: i32 = if (i == 64) 8_388_607 else @intCast(@as(i64, @intCast(i)) * 40_000 - 2_500_000);
        const r: i32 = -l;
        f.* = .{ l, r };
    }
    try std.testing.expectEqual(@as(usize, 128), recorder_inst.pushAdcFrames(&adc_frames));
    try std.testing.expectEqual(@as(usize, 128), try recorder_inst.flush());

    const meters = recorder_inst.meterSnapshot();
    try std.testing.expect(meters.clipped_latched);
    try std.testing.expectEqual(@as(u32, 1), meters.clip_count);
    try std.testing.expectEqual(@as(u64, 128), meters.frames_recorded);
    try std.testing.expect(meters.rms_left > 0.1);
    try std.testing.expect(meters.peak_dbfs_x10 >= -1);

    const total_bytes = try recorder_inst.stop();
    try std.testing.expectEqual(@as(u32, 44 + 128 * 6), total_bytes);
    try std.testing.expect(!recorder_inst.isRecording());

    // Read the written RIFF/WAVE file right back with WavDecoder and verify every sample!
    var sr = dec.SliceByteReader.init(sw.written());
    var wd = try dec.WavDecoder.open(sr.reader());
    try std.testing.expectEqual(@as(u32, 48_000), wd.info().sample_rate_hz);
    try std.testing.expectEqual(@as(u8, 24), wd.info().bit_depth);
    try std.testing.expectEqual(@as(u8, 2), wd.info().channels);
    try std.testing.expectEqual(@as(u64, 128), wd.info().total_frames);

    var decoded: [128][2]f64 = undefined;
    const read_res = wd.readFrames(&decoded);
    try std.testing.expectEqual(@as(usize, 128), read_res.frames_read);
    try std.testing.expect(read_res.end_of_track);
    for (0..128) |i| {
        const exp_l = @as(f64, @floatFromInt(adc_frames[i][0])) / 8_388_608.0;
        const exp_r = @as(f64, @floatFromInt(adc_frames[i][1])) / 8_388_608.0;
        try std.testing.expectApproxEqAbs(exp_l, decoded[i][0], 1e-6);
        try std.testing.expectApproxEqAbs(exp_r, decoded[i][1], 1e-6);
    }

    // Verify CaptureRing overflow drop telemetry & 16-bit mono WAV recording
    var small_buf: [256]u8 = @splat(0);
    var sw16 = rec.SliceByteWriter.init(&small_buf);
    try recorder_inst.start(sw16.writer(), .{ .sample_rate_hz = 44_100, .channels = 1, .bit_depth = 16 });
    var burst: [1200][2]i32 = @splat(.{ 1_000_000, 1_000_000 });
    const pushed = recorder_inst.pushAdcFrames(&burst);
    try std.testing.expectEqual(rec.AudioRecorder.Ring.capacity, pushed);
    try std.testing.expectEqual(@as(u64, 1200 - rec.AudioRecorder.Ring.capacity), recorder_inst.meterSnapshot().dropped_frames);
}

test "WavDecoder feeds DspAudioPipeline cleanly through DecoderPcmSource" {
    var wav_buf: [1200]u8 = undefined;
    var pcm16: [256 * 4]u8 = undefined;
    for (0..256) |i| {
        const s: i16 = if ((i & 1) == 0) 16_384 else -16_384;
        std.mem.writeInt(i16, pcm16[i * 4 ..][0..2], s, .little);
        std.mem.writeInt(i16, pcm16[i * 4 + 2 ..][0..2], s, .little);
    }
    const wav_bytes = buildSyntheticWav(&wav_buf, 1, 2, 48_000, 16, false, &pcm16);

    var sr = dec.SliceByteReader.init(wav_bytes);
    var wd = try dec.WavDecoder.open(sr.reader());
    var dec_src = dec.DecoderPcmSource.init(wd.decoder());

    const CountSink = struct {
        frames: u64 = 0,
        fn write(ctx: *anyopaque, in: []const [2]i32, _: u32, _: u8) usize {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.frames += in.len;
            return in.len;
        }
        fn iface(self: *@This()) audio.PcmSink {
            return .{ .ptr = @ptrCast(self), .writeFrames = write };
        }
    };
    var sink: CountSink = .{};

    var pipe = audio.DspAudioPipeline.init(dec_src.pcmSource(), sink.iface(), .none, 1);
    const qt: audio.QueueTrack = .{
        .track_id = 42,
        .duration_ms = 0,
        .sample_rate_hz = 48_000,
        .bit_depth = 16,
        .codec = .pcm,
    };
    try std.testing.expect(pipe.openTrack(&qt, 0));
    const res = pipe.renderFrames(512);
    try std.testing.expect(res.end_of_track);
    try std.testing.expectEqual(@as(u32, 256), res.frames_produced);
    try std.testing.expectEqual(@as(u64, 256), sink.frames);
}
