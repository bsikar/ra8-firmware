//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Edge-case and protocol-conformance rejection tests for `zig_xz`:
//! covers LZMA2 reset-mode transitions (0x01/0x02/mode 0..3), invalid LZMA
//! props, block header flags/padding/filter validation, block padding, index
//! record verification, stream footer checks, and hostile mutations.

const std = @import("std");
const testing = std.testing;
const xz = @import("zig_xz");
const unarch_fx = @import("unarch_fixtures");

var s_dec: xz.Decoder = undefined;
var s_dict: [128 * 1024]u8 = undefined;
var s_out: [16 * 1024]u8 = undefined;

/// Helper to build a single-block XZ stream with Check=CRC32 from raw header
/// body (excluding size byte and trailing CRC32) and raw LZMA2 payload.
fn buildSingleBlockXz(
    dst: []u8,
    block_flags: u8,
    block_mid: []const u8,
    payload: []const u8,
    plain_for_crc: []const u8,
    uncomp_in_index: u64,
) usize {
    var p: usize = 0;
    // Stream Header
    @memcpy(dst[p .. p + 6], &xz.stream.stream_magic);
    p += 6;
    dst[p] = 0x00;
    dst[p + 1] = 0x01; // CRC32
    std.mem.writeInt(u32, dst[p + 2 .. p + 6][0..4], xz.crc.Crc32.hash(dst[p .. p + 2]), .little);
    p += 6;

    // Block Header
    const bh_start = p;
    const raw_bh = 2 + block_mid.len + 4;
    const bh_len = (raw_bh + 3) & ~@as(usize, 3);
    dst[p] = @intCast((bh_len / 4) - 1);
    dst[p + 1] = block_flags;
    @memcpy(dst[p + 2 .. p + 2 + block_mid.len], block_mid);
    @memset(dst[p + 2 + block_mid.len .. p + bh_len - 4], 0x00);
    std.mem.writeInt(u32, dst[p + bh_len - 4 .. p + bh_len][0..4], xz.crc.Crc32.hash(dst[bh_start .. bh_start + bh_len - 4]), .little);
    p += bh_len;

    // Payload + block padding
    @memcpy(dst[p .. p + payload.len], payload);
    p += payload.len;
    const bpad = (4 - (payload.len & 3)) & 3;
    @memset(dst[p .. p + bpad], 0x00);
    p += bpad;

    // Block Check (CRC32)
    std.mem.writeInt(u32, dst[p .. p + 4][0..4], xz.crc.Crc32.hash(plain_for_crc), .little);
    p += 4;

    // Index
    const idx_start = p;
    dst[p] = 0x00;
    p += 1;
    dst[p] = 0x01; // 1 record
    p += 1;
    const unpadded = bh_len + payload.len + 4;
    p += encodeVli(dst[p..], unpadded);
    p += encodeVli(dst[p..], uncomp_in_index);
    const ipad = (4 - ((p - idx_start) & 3)) & 3;
    @memset(dst[p .. p + ipad], 0x00);
    p += ipad;
    std.mem.writeInt(u32, dst[p .. p + 4][0..4], xz.crc.Crc32.hash(dst[idx_start..p]), .little);
    p += 4;
    const idx_len = p - idx_start;

    // Stream Footer
    var fb: [6]u8 = undefined;
    std.mem.writeInt(u32, fb[0..4], @intCast((idx_len / 4) - 1), .little);
    fb[4] = 0x00;
    fb[5] = 0x01;
    std.mem.writeInt(u32, dst[p .. p + 4][0..4], xz.crc.Crc32.hash(&fb), .little);
    @memcpy(dst[p + 4 .. p + 10], &fb);
    dst[p + 10] = 'Y';
    dst[p + 11] = 'Z';
    p += 12;
    return p;
}

fn encodeVli(dst: []u8, val_in: u64) usize {
    var v = val_in;
    var i: usize = 0;
    while (v >= 0x80) : (i += 1) {
        dst[i] = @as(u8, @truncate(v)) | 0x80;
        v >>= 7;
    }
    dst[i] = @truncate(v);
    return i + 1;
}

test "LZMA2 uncompressed dict-reset (0x01), continuation (0x02), and invalid transitions" {
    var buf: [256]u8 = undefined;
    const mid = [_]u8{ 0x21, 0x01, 0x00 }; // LZMA2, dict=4 KiB

    // Valid: 0x01 ("ABCD") -> 0x02 ("EFGH") -> 0x00
    const good_payload = [_]u8{
        0x01, 0x00, 0x03, 'A', 'B', 'C', 'D',
        0x02, 0x00, 0x03, 'E', 'F', 'G', 'H',
        0x00,
    };
    const len = buildSingleBlockXz(&buf, 0x00, &mid, &good_payload, "ABCDEFGH", 8);
    const n = try xz.decodeSlice(&s_dec, buf[0..len], &s_out, s_dict[0..4096], .{});
    try testing.expectEqualStrings("ABCDEFGH", s_out[0..n]);

    // Invalid: 0x02 without prior dict reset
    const no_dict = [_]u8{ 0x02, 0x00, 0x01, 'A', 'B', 0x00 };
    const l2 = buildSingleBlockXz(&buf, 0x00, &mid, &no_dict, "AB", 2);
    try testing.expectError(error.DataError, xz.decodeSlice(&s_dec, buf[0..l2], &s_out, s_dict[0..4096], .{}));

    // Invalid: reserved LZMA2 control byte 0x03
    const bad_ctrl = [_]u8{ 0x03, 0x00 };
    const l3 = buildSingleBlockXz(&buf, 0x00, &mid, &bad_ctrl, "", 0);
    try testing.expectError(error.DataError, xz.decodeSlice(&s_dec, buf[0..l3], &s_out, s_dict[0..4096], .{}));

    // Invalid: compressed chunk with comp_size < 5 (header says comp_size = 4)
    const short_rc = [_]u8{ 0xE0, 0x00, 0x00, 0x00, 0x03, 0x5D, 0x00, 0x00, 0x00, 0x00, 0x00 };
    const l4 = buildSingleBlockXz(&buf, 0x00, &mid, &short_rc, "A", 1);
    try testing.expectError(error.DataError, xz.decodeSlice(&s_dec, buf[0..l4], &s_out, s_dict[0..4096], .{}));

    // Invalid: non-zero range-coder init byte 0
    const bad_rc0 = [_]u8{ 0xE0, 0x00, 0x00, 0x00, 0x04, 0x5D, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00 };
    const l5 = buildSingleBlockXz(&buf, 0x00, &mid, &bad_rc0, "A", 1);
    try testing.expectError(error.DataError, xz.decodeSlice(&s_dec, buf[0..l5], &s_out, s_dict[0..4096], .{}));

    // Invalid: LZMA props with lc + lp > 4 (e.g. lc=5, lp=0 -> byte = 5)
    const bad_props = [_]u8{ 0xE0, 0x00, 0x00, 0x00, 0x04, 0x05, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 };
    const l6 = buildSingleBlockXz(&buf, 0x00, &mid, &bad_props, "A", 1);
    try testing.expectError(error.DataError, xz.decodeSlice(&s_dec, buf[0..l6], &s_out, s_dict[0..4096], .{}));
}

test "LZMA2 0x01 dict reset invalidates props (rejects mode 0 and mode 1, allows mode 2)" {
    // Grab the first valid LZMA2 mode-3 chunk from unarch_fx.crc32 (starts after 12B stream hdr + block hdr).
    const src = unarch_fx.crc32;
    const bh_len: usize = (@as(usize, src[12]) + 1) * 4;
    const off = 12 + bh_len;
    try testing.expect((src[off] & 0xE0) == 0xE0); // mode 3
    const comp_len = ((@as(usize, src[off + 3]) << 8) | src[off + 4]) + 1;
    const c1 = src[off .. off + 6 + comp_len]; // ctrl(1) + uncomp(2) + comp(2) + props(1) + comp_data

    var payload: [256]u8 = undefined;
    var xz_buf: [512]u8 = undefined;
    const mid = [_]u8{ 0x21, 0x01, 0x00 };

    // Build: c1 (mode 3) + 0x01 dict reset ('B') + mode 0 (must fail!)
    var p: usize = 0;
    @memcpy(payload[p .. p + c1.len], c1);
    p += c1.len;
    @memcpy(payload[p .. p + 4], &[_]u8{ 0x01, 0x00, 0x00, 'B' });
    p += 4;
    payload[p] = 0x80 | (c1[0] & 0x1F); // mode 0
    @memcpy(payload[p + 1 .. p + 5], c1[1..5]);
    @memcpy(payload[p + 5 .. p + 5 + comp_len], c1[6 .. 6 + comp_len]);
    p += 5 + comp_len;
    payload[p] = 0x00;
    p += 1;

    const l_m0 = buildSingleBlockXz(&xz_buf, 0x00, &mid, payload[0..p], "", 0);
    try testing.expectError(error.DataError, xz.decodeSlice(&s_dec, xz_buf[0..l_m0], &s_out, &s_dict, .{}));

    // Same with mode 1 (0xA0): must also fail after 0x01!
    payload[c1.len + 4] = 0xA0 | (c1[0] & 0x1F);
    const l_m1 = buildSingleBlockXz(&xz_buf, 0x00, &mid, payload[0..p], "", 0);
    try testing.expectError(error.DataError, xz.decodeSlice(&s_dec, xz_buf[0..l_m1], &s_out, &s_dict, .{}));

    // Now build with mode 2 (0xC0 + props byte): must SUCCEED!
    const line = "hello xz stream, bounded and fail-closed\n";
    var expected: [line.len * 16 + 1]u8 = undefined;
    for (0..8) |i| @memcpy(expected[i * line.len .. (i + 1) * line.len], line);
    expected[line.len * 8] = 'B';
    for (0..8) |i| @memcpy(expected[line.len * 8 + 1 + i * line.len .. line.len * 8 + 1 + (i + 1) * line.len], line);

    p = 0;
    @memcpy(payload[p .. p + c1.len], c1);
    p += c1.len;
    @memcpy(payload[p .. p + 4], &[_]u8{ 0x01, 0x00, 0x00, 'B' });
    p += 4;
    payload[p] = 0xC0 | (c1[0] & 0x1F); // mode 2 (props + state reset, keeps dict from 0x01)
    @memcpy(payload[p + 1 .. p + c1.len], c1[1..]);
    p += c1.len;
    payload[p] = 0x00;
    p += 1;

    const l_m2 = buildSingleBlockXz(&xz_buf, 0x00, &mid, payload[0..p], &expected, expected.len);
    const got = try xz.decodeSlice(&s_dec, xz_buf[0..l_m2], &s_out, &s_dict, .{});
    try testing.expectEqual(expected.len, got);
    try testing.expectEqualSlices(u8, &expected, s_out[0..got]);
}

test "block header validation: reserved flags, padding, comp/uncomp mismatch, and bad filters" {
    var buf: [256]u8 = undefined;
    const payload = [_]u8{ 0x01, 0x00, 0x01, 'O', 'K', 0x00 };
    const mid = [_]u8{ 0x21, 0x01, 0x00 };

    // 1. Reserved block flag bit 0x04 -> UnsupportedOptions
    const l1 = buildSingleBlockXz(&buf, 0x04, &mid, &payload, "OK", 2);
    try testing.expectError(error.UnsupportedOptions, xz.decodeSlice(&s_dec, buf[0..l1], &s_out, s_dict[0..4096], .{}));

    // 2. Declared compressed_size == 0 -> DataError
    const mid_c0 = [_]u8{ 0x00, 0x21, 0x01, 0x00 };
    const l2 = buildSingleBlockXz(&buf, 0x40, &mid_c0, &payload, "OK", 2);
    try testing.expectError(error.DataError, xz.decodeSlice(&s_dec, buf[0..l2], &s_out, s_dict[0..4096], .{}));

    // 3. Declared compressed_size mismatch (says 5, actual 6) -> DataError
    const mid_cmis = [_]u8{ 0x05, 0x21, 0x01, 0x00 };
    const l3 = buildSingleBlockXz(&buf, 0x40, &mid_cmis, &payload, "OK", 2);
    try testing.expectError(error.DataError, xz.decodeSlice(&s_dec, buf[0..l3], &s_out, s_dict[0..4096], .{}));

    // 4. Declared uncompressed_size mismatch (says 3, actual 2) -> DataError
    const mid_umis = [_]u8{ 0x03, 0x21, 0x01, 0x00 };
    const l4 = buildSingleBlockXz(&buf, 0x80, &mid_umis, &payload, "OK", 2);
    try testing.expectError(error.DataError, xz.decodeSlice(&s_dec, buf[0..l4], &s_out, s_dict[0..4096], .{}));

    // 5. Declared uncompressed_size exceeds max_output_bytes -> fail-fast OutputCapExceeded
    const mid_ubig = [_]u8{ 0x80, 0x10, 0x21, 0x01, 0x00 }; // 2048 bytes
    const l5 = buildSingleBlockXz(&buf, 0x80, &mid_ubig, &payload, "OK", 2);
    var cfg = xz.Config{};
    cfg.limits.max_output_bytes = 512;
    try testing.expectError(error.OutputCapExceeded, xz.decodeSlice(&s_dec, buf[0..l5], &s_out, s_dict[0..4096], cfg));

    // 6. Unsupported filter x86 BCJ (0x04) -> UnsupportedOptions
    const mid_x86 = [_]u8{ 0x04, 0x00, 0x21, 0x01, 0x00 };
    const l6 = buildSingleBlockXz(&buf, 0x01, &mid_x86, &payload, "OK", 2);
    try testing.expectError(error.UnsupportedOptions, xz.decodeSlice(&s_dec, buf[0..l6], &s_out, s_dict[0..4096], .{}));

    // 7. Unaligned ARM BCJ start_offset (1, not multiple of 4) -> UnsupportedOptions
    const mid_arm_bad = [_]u8{ 0x07, 0x04, 0x01, 0x00, 0x00, 0x00, 0x21, 0x01, 0x00 };
    const l7 = buildSingleBlockXz(&buf, 0x01, &mid_arm_bad, &payload, "OK", 2);
    try testing.expectError(error.UnsupportedOptions, xz.decodeSlice(&s_dec, buf[0..l7], &s_out, s_dict[0..4096], .{}));

    // 8. Non-LZMA2 last filter (ARM BCJ alone) -> UnsupportedOptions
    const mid_no_lzma2 = [_]u8{ 0x07, 0x00 };
    const l8 = buildSingleBlockXz(&buf, 0x00, &mid_no_lzma2, &payload, "OK", 2);
    try testing.expectError(error.UnsupportedOptions, xz.decodeSlice(&s_dec, buf[0..l8], &s_out, s_dict[0..4096], .{}));
}

test "padding, index record hash, and stream footer strict verification" {
    var buf: [256]u8 = undefined;
    const payload = [_]u8{ 0x01, 0x00, 0x01, 'O', 'K', 0x00 }; // 6 bytes -> 2 bytes block padding
    const mid = [_]u8{ 0x21, 0x01, 0x00 };
    const total = buildSingleBlockXz(&buf, 0x00, &mid, &payload, "OK", 2);

    // Sanity: baseline decodes cleanly.
    const ok_n = try xz.decodeSlice(&s_dec, buf[0..total], &s_out, s_dict[0..4096], .{});
    try testing.expectEqualStrings("OK", s_out[0..ok_n]);

    // 1. Non-zero block header padding byte (re-signing header CRC32!) -> DataError
    {
        var mut = buf;
        mut[12 + 5] = 0x01; // header padding byte before CRC32
        std.mem.writeInt(u32, mut[12 + 8 .. 12 + 12][0..4], xz.crc.Crc32.hash(mut[12 .. 12 + 8]), .little);
        try testing.expectError(error.DataError, xz.decodeSlice(&s_dec, mut[0..total], &s_out, s_dict[0..4096], .{}));
    }

    // 2. Non-zero block padding byte -> DataError
    {
        var mut = buf;
        mut[12 + 12 + 6] = 0xFF;
        try testing.expectError(error.DataError, xz.decodeSlice(&s_dec, mut[0..total], &s_out, s_dict[0..4096], .{}));
    }

    // 3. Index uncompressed_size mismatch (with valid recomputed Index CRC32!) -> DataError
    {
        var mut = buf;
        const idx_len = buildSingleBlockXz(&mut, 0x00, &mid, &payload, "OK", 99);
        try testing.expectError(error.DataError, xz.decodeSlice(&s_dec, mut[0..idx_len], &s_out, s_dict[0..4096], .{}));
    }

    // 4. Footer magic mismatch (with valid footer CRC32) -> DataError
    {
        var mut = buf;
        mut[total - 1] = 'X';
        try testing.expectError(error.DataError, xz.decodeSlice(&s_dec, mut[0..total], &s_out, s_dict[0..4096], .{}));
    }

    // 5. Footer CRC32 mismatch -> CheckFailed
    {
        var mut = buf;
        mut[total - 12] ^= 0x01;
        try testing.expectError(error.CheckFailed, xz.decodeSlice(&s_dec, mut[0..total], &s_out, s_dict[0..4096], .{}));
    }

    // 6. Footer stream flags mismatch (re-signing footer CRC32!) -> DataError
    {
        var mut = buf;
        const f_start = total - 12;
        mut[f_start + 9] = 0x04; // header had 0x01
        std.mem.writeInt(u32, mut[f_start .. f_start + 4][0..4], xz.crc.Crc32.hash(mut[f_start + 4 .. f_start + 10]), .little);
        try testing.expectError(error.DataError, xz.decodeSlice(&s_dec, mut[0..total], &s_out, s_dict[0..4096], .{}));
    }

    // 7. Footer backward_size mismatch (re-signing footer CRC32!) -> DataError
    {
        var mut = buf;
        const f_start = total - 12;
        mut[f_start + 4] ^= 0x01;
        std.mem.writeInt(u32, mut[f_start .. f_start + 4][0..4], xz.crc.Crc32.hash(mut[f_start + 4 .. f_start + 10]), .little);
        try testing.expectError(error.DataError, xz.decodeSlice(&s_dec, mut[0..total], &s_out, s_dict[0..4096], .{}));
    }

    // 8. Unaligned 2-byte zero stream padding in concatenated mode -> TruncatedInput
    {
        var mut: [300]u8 = undefined;
        @memcpy(mut[0..total], buf[0..total]);
        mut[total] = 0x00;
        mut[total + 1] = 0x00;
        try testing.expectError(
            error.TruncatedInput,
            xz.decodeSlice(&s_dec, mut[0 .. total + 2], &s_out, s_dict[0..4096], .{ .allow_concatenated = true }),
        );
    }
}

test "hostile mutations: magic, mid-stream corruption, block check, truncation, trailing, small out" {
    var mut: [4200]u8 = undefined;
    const src = unarch_fx.crc64_4k;

    try testing.expectError(error.InvalidMagic, xz.decodeSlice(&s_dec, "NOT_XZ_STREAM_012345", &s_out, &s_dict, .{}));

    @memcpy(mut[0..src.len], src);
    mut[src.len / 2] ^= 0xFF;
    const r = xz.decodeSlice(&s_dec, mut[0..src.len], &s_out, &s_dict, .{});
    try testing.expect(r == error.DataError or r == error.CheckFailed);

    @memcpy(mut[0..src.len], src);
    mut[src.len - 25] ^= 0x01;
    try testing.expectError(error.CheckFailed, xz.decodeSlice(&s_dec, mut[0..src.len], &s_out, &s_dict, .{}));

    try testing.expectError(error.TruncatedInput, xz.decodeSlice(&s_dec, src[0 .. src.len - 8], &s_out, &s_dict, .{}));

    @memcpy(mut[0..src.len], src);
    @memset(mut[src.len .. src.len + 4], 0xA5);
    try testing.expectError(error.TrailingData, xz.decodeSlice(&s_dec, mut[0 .. src.len + 4], &s_out, &s_dict, .{}));

    try testing.expectError(error.OutputBufferTooSmall, xz.decodeSlice(&s_dec, src, s_out[0..1024], &s_dict, .{}));
    try testing.expectError(error.InvalidDictBuffer, xz.decodeSlice(&s_dec, src, &s_out, s_dict[0..2048], .{}));
}
