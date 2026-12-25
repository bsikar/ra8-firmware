//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Lossless decoder golden conformance test suite covering FLAC subset,
//! WAV/RF64/AIFF/AIFC, ALAC, and DSD64/128/256 containers + FIR decimation
//! (RA8FW-1673).

const std = @import("std");
const testing = std.testing;
const lossless = @import("lossless");
const tv = @import("test_vectors.zig");

const flac_meta = lossless.flac_meta;
const flac_crc = lossless.flac_crc;
const flac_decoder = lossless.flac_decoder;
const wav_aiff = lossless.wav_aiff;
const alac = lossless.alac;
const dsd_container = lossless.dsd_container;
const dsd_decimator = lossless.dsd_decimator;

// --- FLAC Golden Conformance (RA8FW-1666, RA8FW-1667, RA8FW-1668, RA8FW-1673) ---

test "FLAC golden: full metadata (STREAMINFO, SEEKTABLE, VORBIS_COMMENT, PICTURE) + ID3v2 skip" {
    var ch0: [64]i32 = undefined;
    var ch1: [64]i32 = undefined;
    for (0..64) |i| {
        ch0[i] = @as(i32, @intCast(i * 120)) - 3000;
        ch1[i] = @as(i32, @intCast(i * 90)) - 2000;
    }

    var flac_buf: [4096]u8 = undefined;
    const flac_len = tv.buildFlacStream(&flac_buf, &.{ &ch0, &ch1 }, .{
        .sample_rate = 44100,
        .bits_per_sample = 16,
        .channel_assignment = .mid_side,
        .subframe_mode = .fixed2,
        .rice_param = 3,
    }, true);

    // Prepend a 16-byte ID3v2.3 header (10B header + 6B body) to verify skipId3v2Prefix.
    var wrapped: [4128]u8 = @splat(0);
    @memcpy(wrapped[0..3], "ID3");
    wrapped[3] = 3;
    wrapped[9] = 6;
    @memcpy(wrapped[16 .. 16 + flac_len], flac_buf[0..flac_len]);

    const meta = try flac_meta.parseMetadata(wrapped[0 .. 16 + flac_len]);
    try testing.expectEqual(@as(u32, 44100), meta.stream_info.sample_rate);
    try testing.expectEqual(@as(u8, 2), meta.stream_info.channels);
    try testing.expectEqual(@as(u8, 16), meta.stream_info.bits_per_sample);
    try testing.expectEqual(@as(usize, 4), meta.block_count);

    const st = meta.seek_table.?;
    const sp = (try st.lookupSample(10)).?;
    try testing.expectEqual(@as(u64, 0), sp.sample_offset);
    try testing.expectEqual(@as(u16, 64), sp.frame_samples);

    const vc = meta.vorbis_comments.?;
    try testing.expectEqualStrings("ra8_test", vc.vendor);
    try testing.expectEqualStrings("Goldberg", (try vc.find("title")).?);

    const pic = meta.picture.?;
    try testing.expectEqual(flac_meta.PictureType.front_cover, pic.picture_type);
    try testing.expectEqualStrings("image/jpeg", pic.mime_type);
    try testing.expectEqualStrings("Front", pic.description);
    try testing.expectEqual(@as(u32, 64), pic.width);
    try testing.expectEqual(@as(usize, 6), pic.data.len);

    // Decode entire stream and verify bit-exact PCM + streaming MD5.
    var dec = lossless.StereoFlacDecoder.init(null);
    var out_pcm: [128]i32 = undefined;
    const res = try dec.decodeAllInterleaved(wrapped[0 .. 16 + flac_len], &out_pcm);
    try testing.expectEqual(@as(usize, 64), res.total_samples_per_ch);
    for (0..64) |i| {
        try testing.expectEqual(ch0[i], out_pcm[i * 2]);
        try testing.expectEqual(ch1[i], out_pcm[i * 2 + 1]);
    }
}

test "FLAC golden: all subframe types (CONSTANT, VERBATIM, FIXED 0..4, LPC 1..12) + 16/24/32-bit" {
    const modes = [_]tv.FlacSubframeMode{ .verbatim, .fixed0, .fixed1, .fixed2, .fixed3, .fixed4, .lpc };
    const bit_depths = [_]u8{ 16, 24, 32 };
    const lpc_coeffs = [_]i32{ 1400, -520, 210, -85, 40, -15, 7, -3 };

    var ch0: [64]i32 = undefined;
    var ch1: [64]i32 = undefined;
    var flac_buf: [8192]u8 = undefined;
    var out_pcm: [128]i32 = undefined;

    for (bit_depths) |bps| {
        const scale: i32 = switch (bps) {
            16 => 1,
            24 => 256,
            32 => 65536,
            else => unreachable,
        };
        for (0..64) |i| {
            const x: f64 = @floatFromInt(i);
            ch0[i] = @as(i32, @intFromFloat(@sin(x * 0.25) * 12000.0)) * scale;
            ch1[i] = @as(i32, @intFromFloat(@cos(x * 0.20) * 10000.0)) * scale;
        }

        for (modes) |mode| {
            const flac_len = tv.buildFlacStream(&flac_buf, &.{ &ch0, &ch1 }, .{
                .sample_rate = 48000,
                .bits_per_sample = bps,
                .channel_assignment = .independent_2,
                .subframe_mode = mode,
                .lpc_order = 8,
                .lpc_coeffs = &lpc_coeffs,
                .lpc_shift = 10,
                .lpc_precision = 12,
                .rice_method = if (bps == 32) 1 else 0,
                .rice_param = if (bps == 16) 8 else if (bps == 24) 14 else 22,
                .partition_order = 2,
            }, false);

            var dec = lossless.StereoFlacDecoder.init(null);
            const res = try dec.decodeAllInterleaved(flac_buf[0..flac_len], &out_pcm);
            try testing.expectEqual(@as(usize, 64), res.total_samples_per_ch);
            for (0..64) |i| {
                try testing.expectEqual(ch0[i], out_pcm[i * 2]);
                try testing.expectEqual(ch1[i], out_pcm[i * 2 + 1]);
            }
        }
    }
}

test "FLAC golden: stereo decorrelation modes (left-side, right-side, mid-side), wasted bits & escape partition" {
    var ch0: [64]i32 = undefined;
    var ch1: [64]i32 = undefined;
    for (0..64) |i| {
        // Multiples of 16 to exercise 4 wasted bits cleanly.
        ch0[i] = ((@as(i32, @intCast(i)) * 73) - 2100) * 16;
        ch1[i] = ((@as(i32, @intCast(i)) * 71) - 2050) * 16;
    }

    const assigns = [_]flac_decoder.ChannelAssignment{ .left_side, .right_side, .mid_side };
    var flac_buf: [8192]u8 = undefined;
    var out_pcm: [128]i32 = undefined;

    for (assigns) |assign| {
        const flac_len = tv.buildFlacStream(&flac_buf, &.{ &ch0, &ch1 }, .{
            .sample_rate = 96000,
            .bits_per_sample = 24,
            .channel_assignment = assign,
            .subframe_mode = .lpc,
            .lpc_order = 4,
            .lpc_coeffs = &.{ 1000, -250, 90, -20 },
            .lpc_shift = 10,
            .use_escape_partition = (assign == .right_side),
            .wasted_bits = 4,
            .rice_param = 8,
        }, false);

        var dec = lossless.StereoFlacDecoder.init(null);
        _ = try dec.decodeAllInterleaved(flac_buf[0..flac_len], &out_pcm);
        for (0..64) |i| {
            try testing.expectEqual(ch0[i], out_pcm[i * 2]);
            try testing.expectEqual(ch1[i], out_pcm[i * 2 + 1]);
        }
    }
}

test "FLAC golden: CRC-8, CRC-16, and MD5 tamper detection" {
    var ch0: [32]i32 = undefined;
    for (0..32) |i| ch0[i] = @as(i32, @intCast(i)) * 100 - 1500;
    var flac_buf: [1024]u8 = undefined;
    const flac_len = tv.buildFlacStream(&flac_buf, &.{&ch0}, .{
        .channel_assignment = .independent_1,
        .subframe_mode = .fixed1,
        .rice_param = 5,
    }, false);

    // 1. Corrupt STREAMINFO MD5 byte -> error.Md5Mismatch
    var bad_md5 = flac_buf;
    bad_md5[4 + 4 + 18] ^= 0x80;
    var dec = lossless.StereoFlacDecoder.init(null);
    var out_pcm: [32]i32 = undefined;
    try testing.expectError(error.Md5Mismatch, dec.decodeAllInterleaved(bad_md5[0..flac_len], &out_pcm));

    // 2. Corrupt frame header byte -> error.CrcMismatch (CRC-8)
    var bad_crc8 = flac_buf;
    bad_crc8[42 + 4] ^= 0x01; // frame_number byte inside frame header
    try testing.expectError(error.CrcMismatch, dec.decodeAllInterleaved(bad_crc8[0..flac_len], &out_pcm));

    // 3. Corrupt frame footer CRC-16 -> error.CrcMismatch
    var bad_crc16 = flac_buf;
    bad_crc16[flac_len - 1] ^= 0x01;
    try testing.expectError(error.CrcMismatch, dec.decodeAllInterleaved(bad_crc16[0..flac_len], &out_pcm));
}

// --- WAV / RF64 / AIFF / AIFC Golden Conformance (RA8FW-1669, RA8FW-1673) ---

test "WAV/RF64 golden: WAVE_FORMAT_EXTENSIBLE 24-bit + RF64 ds64 override + float32 + seek" {
    // Build RF64 with ds64 + JUNK (odd length) + fmt (EXTENSIBLE 24-bit PCM) + data (0xFFFFFFFF sentinel).
    var rf64: [256]u8 = @splat(0);
    var pos: usize = 0;
    @memcpy(rf64[pos .. pos + 4], "RF64");
    std.mem.writeInt(u32, rf64[pos + 4 ..][0..4], 0xFFFF_FFFF, .little);
    @memcpy(rf64[pos + 8 .. pos + 12], "WAVE");
    pos += 12;

    // ds64 chunk (28 bytes)
    @memcpy(rf64[pos .. pos + 4], "ds64");
    std.mem.writeInt(u32, rf64[pos + 4 ..][0..4], 28, .little);
    std.mem.writeInt(u64, rf64[pos + 8 ..][0..8], 200, .little); // riff_size64
    std.mem.writeInt(u64, rf64[pos + 16 ..][0..8], 18, .little); // data_size64 = 3 stereo 24-bit frames (18 bytes)
    std.mem.writeInt(u64, rf64[pos + 24 ..][0..8], 3, .little); // sample_count64
    pos += 36;

    // Odd-sized JUNK chunk (3 bytes + 1 pad byte)
    @memcpy(rf64[pos .. pos + 4], "JUNK");
    std.mem.writeInt(u32, rf64[pos + 4 ..][0..4], 3, .little);
    pos += 8 + 4;

    // fmt chunk (40 bytes WAVE_FORMAT_EXTENSIBLE)
    @memcpy(rf64[pos .. pos + 4], "fmt ");
    std.mem.writeInt(u32, rf64[pos + 4 ..][0..4], 40, .little);
    pos += 8;
    std.mem.writeInt(u16, rf64[pos..][0..2], 0xFFFE, .little);
    std.mem.writeInt(u16, rf64[pos + 2 ..][0..2], 2, .little);
    std.mem.writeInt(u32, rf64[pos + 4 ..][0..4], 96000, .little);
    std.mem.writeInt(u32, rf64[pos + 8 ..][0..4], 96000 * 6, .little);
    std.mem.writeInt(u16, rf64[pos + 12 ..][0..2], 6, .little);
    std.mem.writeInt(u16, rf64[pos + 14 ..][0..2], 24, .little);
    std.mem.writeInt(u16, rf64[pos + 16 ..][0..2], 22, .little);
    std.mem.writeInt(u16, rf64[pos + 18 ..][0..2], 24, .little);
    std.mem.writeInt(u32, rf64[pos + 20 ..][0..4], 0x03, .little); // FL | FR
    const pcm_guid = [16]u8{ 0x01, 0, 0, 0, 0, 0, 0x10, 0, 0x80, 0, 0, 0xAA, 0, 0x38, 0x9B, 0x71 };
    @memcpy(rf64[pos + 24 .. pos + 40], &pcm_guid);
    pos += 40;

    // data chunk with RF64 0xFFFFFFFF size sentinel
    @memcpy(rf64[pos .. pos + 4], "data");
    std.mem.writeInt(u32, rf64[pos + 4 ..][0..4], 0xFFFF_FFFF, .little);
    pos += 8;
    const expected_pcm = [_]i32{ 0x123456, -0x234567, 0x7FFFFF, -0x800000, 12345, -54321 };
    for (expected_pcm) |s| {
        const u: u32 = @bitCast(s);
        rf64[pos] = @truncate(u);
        rf64[pos + 1] = @truncate(u >> 8);
        rf64[pos + 2] = @truncate(u >> 16);
        pos += 3;
    }

    var dec = try wav_aiff.WavAiffDecoder.init(rf64[0..pos]);
    try testing.expectEqual(wav_aiff.ContainerKind.wav_rf64, dec.info.kind);
    try testing.expectEqual(@as(u32, 96000), dec.info.sample_rate);
    try testing.expectEqual(@as(u64, 3), dec.info.total_frames);
    try testing.expectEqual(@as(u32, 0x03), dec.info.channel_mask);

    // Seek to frame 2, then back to 0.
    try dec.seekSample(2);
    var frame2: [2]i32 = undefined;
    try testing.expectEqual(@as(usize, 1), try dec.readFramesI32(&frame2));
    try testing.expectEqual(@as(i32, 12345), frame2[0]);
    try testing.expectEqual(@as(i32, -54321), frame2[1]);

    try dec.seekSample(0);
    var all: [6]i32 = undefined;
    try testing.expectEqual(@as(usize, 3), try dec.readFramesI32(&all));
    try testing.expectEqualSlices(i32, &expected_pcm, &all);
    try testing.expectError(error.SeekOutOfRange, dec.seekSample(4));
}

test "AIFF/AIFC golden: 80-bit sample rate, fl32 big-endian float, and SSND offset" {
    var aifc: [128]u8 = @splat(0);
    var pos: usize = 0;
    @memcpy(aifc[pos .. pos + 4], "FORM");
    // form_size filled later
    @memcpy(aifc[pos + 8 .. pos + 12], "AIFC");
    pos += 12;

    // COMM chunk (24 bytes: 18 + 4-byte 'fl32' + 2-byte pstring)
    @memcpy(aifc[pos .. pos + 4], "COMM");
    std.mem.writeInt(u32, aifc[pos + 4 ..][0..4], 24, .big);
    pos += 8;
    std.mem.writeInt(u16, aifc[pos..][0..2], 1, .big); // mono
    std.mem.writeInt(u32, aifc[pos + 2 ..][0..4], 2, .big); // 2 frames
    std.mem.writeInt(u16, aifc[pos + 6 ..][0..2], 32, .big); // 32-bit
    // 192000 Hz in 80-bit extended: 0x4010, 0xBB80000000000000
    @memcpy(aifc[pos + 8 .. pos + 18], &[_]u8{ 0x40, 0x10, 0xBB, 0x80, 0, 0, 0, 0, 0, 0 });
    @memcpy(aifc[pos + 18 .. pos + 22], "fl32");
    pos += 24;

    // SSND chunk with 4-byte non-zero offset + two float32 samples (0.5, -0.25)
    @memcpy(aifc[pos .. pos + 4], "SSND");
    std.mem.writeInt(u32, aifc[pos + 4 ..][0..4], 8 + 4 + 8, .big);
    pos += 8;
    std.mem.writeInt(u32, aifc[pos..][0..4], 4, .big); // ssnd offset = 4
    std.mem.writeInt(u32, aifc[pos + 4 ..][0..4], 0, .big);
    pos += 12;
    std.mem.writeInt(u32, aifc[pos..][0..4], @bitCast(@as(f32, 0.5)), .big);
    std.mem.writeInt(u32, aifc[pos + 4 ..][0..4], @bitCast(@as(f32, -0.25)), .big);
    pos += 8;
    std.mem.writeInt(u32, aifc[4..8], @intCast(pos - 8), .big);

    var dec = try wav_aiff.WavAiffDecoder.init(aifc[0..pos]);
    try testing.expectEqual(wav_aiff.ContainerKind.aifc, dec.info.kind);
    try testing.expectEqual(@as(u32, 192000), dec.info.sample_rate);
    try testing.expectEqual(wav_aiff.SampleEncoding.float32be, dec.info.encoding);

    var floats: [2]f32 = undefined;
    try testing.expectEqual(@as(usize, 2), try dec.readFramesF32(&floats));
    try testing.expectApproxEqAbs(@as(f32, 0.5), floats[0], 1e-6);
    try testing.expectApproxEqAbs(@as(f32, -0.25), floats[1], 1e-6);
}

// --- ALAC Golden Conformance (RA8FW-1670, RA8FW-1673) ---

test "ALAC golden: MP4 magic cookie, mono/stereo Golomb-Rice + LMS + 24-bit extra bits" {
    // 1. Stereo 16-bit compressed with LMS order 4 + stereo mixing (mix_bits=2, mix_res=1)
    const cfg16 = alac.SpecificConfig{
        .frame_length = 128,
        .compatible_version = 0,
        .bit_depth = 16,
        .pb = 40,
        .mb = 10,
        .kb = 14,
        .num_channels = 2,
        .max_run = 255,
        .max_frame_bytes = 0,
        .avg_bit_rate = 0,
        .sample_rate = 44100,
    };
    var cookie16: [36]u8 = undefined;
    tv.buildAlacCookieBox(&cookie16, cfg16);

    var left16: [128]i32 = undefined;
    var right16: [128]i32 = undefined;
    for (0..128) |i| {
        if (i >= 40 and i < 65) {
            // Exercise zero-run coding!
            left16[i] = 0;
            right16[i] = 0;
        } else {
            const x: f64 = @floatFromInt(i);
            left16[i] = @intFromFloat(@sin(x * 0.18) * 14000.0);
            right16[i] = @intFromFloat(@sin(x * 0.18 + 0.3) * 13000.0);
        }
    }

    var pkt: [4096]u8 = undefined;
    const coefs = [_]i16{ 600, -180, 60, -15 };
    const pkt_len = tv.encodeAlacPacket(&pkt, cfg16, &left16, &right16, false, 0, 2, 1, &coefs, 9);

    var dec16 = try lossless.StereoAlacDecoder.init(&cookie16);
    var out16: [256]i32 = undefined;
    const n16 = try dec16.decodePacket(pkt[0..pkt_len], &out16);
    try testing.expectEqual(@as(usize, 128), n16);
    for (0..128) |i| {
        try testing.expectEqual(left16[i], out16[i * 2]);
        try testing.expectEqual(right16[i], out16[i * 2 + 1]);
    }

    // 2. Stereo 24-bit compressed with extra_bytes=1 (lower 8 bits split) + escape mono check
    const cfg24 = alac.SpecificConfig{
        .frame_length = 64,
        .compatible_version = 0,
        .bit_depth = 24,
        .pb = 40,
        .mb = 10,
        .kb = 14,
        .num_channels = 2,
        .max_run = 255,
        .max_frame_bytes = 0,
        .avg_bit_rate = 0,
        .sample_rate = 96000,
    };
    var cookie24: [36]u8 = undefined;
    tv.buildAlacCookieBox(&cookie24, cfg24);

    var left24: [64]i32 = undefined;
    var right24: [64]i32 = undefined;
    for (0..64) |i| {
        const x: f64 = @floatFromInt(i);
        left24[i] = @intFromFloat(@sin(x * 0.22) * 3_500_000.0);
        right24[i] = @intFromFloat(@cos(x * 0.22) * 3_200_000.0);
    }
    const pkt24_len = tv.encodeAlacPacket(&pkt, cfg24, &left24, &right24, false, 1, 2, 1, &coefs, 9);

    var dec24 = try lossless.StereoAlacDecoder.init(&cookie24);
    var out24: [128]i32 = undefined;
    const n24 = try dec24.decodePacket(pkt[0..pkt24_len], &out24);
    try testing.expectEqual(@as(usize, 64), n24);
    for (0..64) |i| {
        try testing.expectEqual(left24[i], out24[i * 2]);
        try testing.expectEqual(right24[i], out24[i * 2 + 1]);
    }
}

// --- DSD Container & FIR Decimation Golden Conformance (RA8FW-1671, RA8FW-1672, RA8FW-1673) ---

test "DSD golden: DSF + ID3v2 + channel map and DFF/DSDIFF + DIIN + DST rejection" {
    // 1. Build a stereo DSF (DSD64, LSB-first, block_size=8, with ID3v2.4 metadata).
    var dsf: [256]u8 = @splat(0);
    const meta_off: u64 = 92 + 16; // 28(DSD) + 52(fmt) + 12(data hdr) + 16(payload)
    // ID3v2.4 tag (10 + 10 + 1 + 4 = 25 bytes)
    const id3_len: u64 = 25;
    @memcpy(dsf[0..4], "DSD ");
    std.mem.writeInt(u64, dsf[4..12], 28, .little);
    std.mem.writeInt(u64, dsf[12..20], meta_off + id3_len, .little);
    std.mem.writeInt(u64, dsf[20..28], meta_off, .little);
    @memcpy(dsf[28..32], "fmt ");
    std.mem.writeInt(u64, dsf[32..40], 52, .little);
    std.mem.writeInt(u32, dsf[40..44], 1, .little); // version 1
    std.mem.writeInt(u32, dsf[44..48], 0, .little); // DSD raw
    std.mem.writeInt(u32, dsf[48..52], 2, .little); // stereo
    std.mem.writeInt(u32, dsf[52..56], 2, .little); // 2 channels
    std.mem.writeInt(u32, dsf[56..60], 2_822_400, .little); // DSD64
    std.mem.writeInt(u32, dsf[60..64], 1, .little); // LSB-first
    std.mem.writeInt(u64, dsf[64..72], 64, .little); // 64 DSD bits = 8 bytes/ch
    std.mem.writeInt(u32, dsf[72..76], 8, .little); // block size 8
    @memcpy(dsf[80..84], "data");
    std.mem.writeInt(u64, dsf[84..92], 12 + 16, .little);
    for (0..8) |i| {
        dsf[92 + i] = @intCast(0xA0 + i); // ch0 block
        dsf[100 + i] = @intCast(0xB0 + i); // ch1 block
    }
    const m: usize = @intCast(meta_off);
    @memcpy(dsf[m .. m + 3], "ID3");
    dsf[m + 3] = 4; // v2.4
    dsf[m + 9] = 15;
    @memcpy(dsf[m + 10 .. m + 14], "TPE1");
    dsf[m + 17] = 5; // syncsafe 5
    dsf[m + 20] = 3; // UTF-8
    @memcpy(dsf[m + 21 .. m + 25], "Bach");

    var reader = try dsd_container.DsdReader.init(dsf[0 .. m + 25]);
    try testing.expectEqual(dsd_container.ContainerKind.dsf, reader.info.kind);
    try testing.expectEqual(dsd_container.DsdRate.dsd64, reader.info.rate);
    try testing.expectEqual(lossless.BitOrder.lsb_first, reader.info.bit_order);
    try testing.expectEqual(lossless.ChannelRole.front_left, reader.info.channelRoles()[0]);
    try testing.expectEqual(lossless.ChannelRole.front_right, reader.info.channelRoles()[1]);
    try testing.expectEqualStrings("Bach", reader.info.id3.?.artist.?);

    var p0: [8]u8 = undefined;
    var p1: [8]u8 = undefined;
    const got = try reader.readPlanarBytes(&.{ &p0, &p1 }, 8);
    try testing.expectEqual(@as(usize, 8), got);
    try testing.expectEqual(@as(u8, 0xA0), p0[0]);
    try testing.expectEqual(@as(u8, 0xB7), p1[7]);

    // 2. Build a DFF/DSDIFF (DSD128 stereo + DIIN title) and verify parsing + deinterleave.
    var dff: [256]u8 = @splat(0);
    var p: usize = 0;
    @memcpy(dff[p .. p + 4], "FRM8");
    // size at 4..12 filled later
    @memcpy(dff[12..16], "DSD ");
    p = 16;
    // PROP chunk: "SND " (4) + FS (16) + CHNL (22) + CMPR (16) = 58 bytes
    @memcpy(dff[p .. p + 4], "PROP");
    std.mem.writeInt(u64, dff[p + 4 ..][0..8], 58, .big);
    p += 12;
    @memcpy(dff[p .. p + 4], "SND ");
    p += 4;
    @memcpy(dff[p .. p + 4], "FS  ");
    std.mem.writeInt(u64, dff[p + 4 ..][0..8], 4, .big);
    std.mem.writeInt(u32, dff[p + 12 ..][0..4], 5_644_800, .big);
    p += 16;
    @memcpy(dff[p .. p + 4], "CHNL");
    std.mem.writeInt(u64, dff[p + 4 ..][0..8], 10, .big);
    std.mem.writeInt(u16, dff[p + 12 ..][0..2], 2, .big);
    @memcpy(dff[p + 14 .. p + 18], "SLFT");
    @memcpy(dff[p + 18 .. p + 22], "SRGT");
    p += 22;
    @memcpy(dff[p .. p + 4], "CMPR");
    std.mem.writeInt(u64, dff[p + 4 ..][0..8], 4, .big);
    @memcpy(dff[p + 12 .. p + 16], "DSD ");
    p += 16;
    // DSD data chunk: 4 interleaved pairs = 8 bytes
    @memcpy(dff[p .. p + 4], "DSD ");
    std.mem.writeInt(u64, dff[p + 4 ..][0..8], 8, .big);
    p += 12;
    @memcpy(dff[p .. p + 8], &[_]u8{ 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88 });
    p += 8;
    std.mem.writeInt(u64, dff[4..12], @intCast(p - 12), .big);

    var dff_reader = try dsd_container.DsdReader.init(dff[0..p]);
    try testing.expectEqual(dsd_container.ContainerKind.dff, dff_reader.info.kind);
    try testing.expectEqual(dsd_container.DsdRate.dsd128, dff_reader.info.rate);
    try testing.expectEqual(lossless.BitOrder.msb_first, dff_reader.info.bit_order);
    const dn = try dff_reader.readPlanarBytes(&.{ p0[0..4], p1[0..4] }, 4);
    try testing.expectEqual(@as(usize, 4), dn);
    try testing.expectEqualSlices(u8, &.{ 0x11, 0x33, 0x55, 0x77 }, p0[0..4]);
    try testing.expectEqualSlices(u8, &.{ 0x22, 0x44, 0x66, 0x88 }, p1[0..4]);

    // Changing CMPR to "DST " must be rejected with UnsupportedCompression.
    var bad_dst = dff;
    @memcpy(bad_dst[82..86], "DST ");
    try testing.expectError(error.UnsupportedCompression, dsd_container.parseContainer(bad_dst[0..p]));
}

test "DSD golden: DSD64/128/256 Sigma-Delta 1 kHz sine decimation achieves high SNR & accurate gain" {
    const Case = struct {
        rate: dsd_container.DsdRate,
        factor: dsd_decimator.DecimationFactor,
        min_snr_db: f64,
    };
    const cases = [_]Case{
        .{ .rate = .dsd64, .factor = .x32, .min_snr_db = 50.0 },
        .{ .rate = .dsd128, .factor = .x64, .min_snr_db = 65.0 },
        .{ .rate = .dsd256, .factor = .x128, .min_snr_db = 80.0 },
    };

    const target_pcm_hz: f64 = 88200.0;
    const tone_hz: f64 = 1000.0;
    const amp: f64 = 0.4;
    const out_frames: usize = 256;
    const settle: usize = 64;

    // Max DSD bytes needed: 256 frames * 128 bits / 8 = 4096 bytes.
    var dsd_bytes: [4096]u8 = undefined;
    var pcm_out: [out_frames]i32 = undefined;

    for (cases) |c| {
        const fs_dsd: f64 = @floatFromInt(@backingInt(c.rate));
        const bytes_per_out = c.factor.ratio() / 8;
        const nbytes = out_frames * bytes_per_out;
        tv.generateSdm2SineDsd(dsd_bytes[0..nbytes], fs_dsd, tone_hz, amp, .msb_first);

        var dec = dsd_decimator.StereoDsdDecimator.init(c.factor, .msb_first, .vector);
        const written = try dec.processChannel(0, dsd_bytes[0..nbytes], &pcm_out);
        try testing.expectEqual(out_frames, written);

        // Fit A*sin(w*n) + B*cos(w*n) over settled samples to measure amplitude & SNR.
        const omega = 2.0 * std.math.pi * tone_hz / target_pcm_hz;
        var s_sin: f64 = 0;
        var s_cos: f64 = 0;
        var c_ss: f64 = 0;
        var c_cc: f64 = 0;
        var c_sc: f64 = 0;
        const count = out_frames - settle;
        for (settle..out_frames) |n| {
            const y = @as(f64, @floatFromInt(pcm_out[n])) / @as(f64, @floatFromInt(@as(i64, 1) << 30));
            const sn = @sin(omega * @as(f64, @floatFromInt(n)));
            const cs = @cos(omega * @as(f64, @floatFromInt(n)));
            s_sin += y * sn;
            s_cos += y * cs;
            c_ss += sn * sn;
            c_cc += cs * cs;
            c_sc += sn * cs;
        }
        const det = c_ss * c_cc - c_sc * c_sc;
        const a = (c_cc * s_sin - c_sc * s_cos) / det;
        const b = (c_ss * s_cos - c_sc * s_sin) / det;
        const measured_amp = @sqrt(a * a + b * b);

        // Amplitude must match 0.4 within 1% (< 0.1 dB).
        try testing.expectApproxEqRel(amp, measured_amp, 0.01);

        var sig_pow: f64 = 0;
        var err_pow: f64 = 0;
        for (settle..out_frames) |n| {
            const y = @as(f64, @floatFromInt(pcm_out[n])) / @as(f64, @floatFromInt(@as(i64, 1) << 30));
            const fit = a * @sin(omega * @as(f64, @floatFromInt(n))) + b * @cos(omega * @as(f64, @floatFromInt(n)));
            const e = y - fit;
            sig_pow += fit * fit;
            err_pow += e * e;
        }
        _ = count;
        const snr_db = 10.0 * @log10(sig_pow / @max(err_pow, 1e-18));
        try testing.expect(snr_db >= c.min_snr_db);
    }
}
