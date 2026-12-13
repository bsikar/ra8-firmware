//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for zig_webp components: ScratchArena, RIFF/WEBP container parser,
//! bit readers, VP8L Huffman tables, VP8L transforms, ALPH filters, VP8 WHT/IDCT,
//! intra prediction, loop filter, and BT.601 YUV->RGB math.

const std = @import("std");
const testing = std.testing;
const webp = @import("zig_webp");

test "ScratchArena alignment, rewind, high_water, and exhaustion" {
    var backing: [128]u8 align(16) = undefined;
    var a = webp.ScratchArena.init(&backing);

    const b1 = try a.allocBytes(3, 1);
    try testing.expectEqual(@as(usize, 3), b1.len);

    const m = a.mark();
    const u32s = try a.allocZeroed(u32, 8);
    try testing.expect(@intFromPtr(u32s.ptr) % @alignOf(u32) == 0);
    for (u32s) |v| try testing.expectEqual(@as(u32, 0), v);

    try testing.expectError(error.ScratchExhausted, a.allocBytes(200, 1));
    const hw = a.high_water;
    try testing.expect(hw >= 36);

    a.rewind(m);
    try testing.expectEqual(@as(usize, 3), a.offset);
    try testing.expectEqual(hw, a.high_water);
}

test "container probe enforces dimension limits and rejects malformed headers" {
    try testing.expectError(error.EmptyInput, webp.probe(&.{}));
    try testing.expectError(error.Truncated, webp.probe("RIFF\x04\x00\x00\x00WEBP"));
    try testing.expectError(error.InvalidHeader, webp.probe("XXXX\x10\x00\x00\x00WEBPVP8L\x05\x00\x00\x00\x2f\x00\x00\x00\x00"));

    // Construct minimal oversized VP8L header: 8193 x 2
    var oversized: [25]u8 = undefined;
    @memcpy(oversized[0..4], "RIFF");
    std.mem.writeInt(u32, oversized[4..8], 17, .little);
    @memcpy(oversized[8..12], "WEBP");
    @memcpy(oversized[12..16], "VP8L");
    std.mem.writeInt(u32, oversized[16..20], 5, .little);
    oversized[20] = 0x2f;
    std.mem.writeInt(u32, oversized[21..25], (8193 - 1) | ((2 - 1) << 14), .little);

    const info = try webp.probe(&oversized);
    try testing.expectEqual(@as(u32, 8193), info.width);
    try testing.expectEqual(@as(u32, 2), info.height);
    try testing.expectError(error.DimensionTooLarge, webp.probeWithLimit(&oversized, 8192));

    // Reject non-zero VP8L version bits.
    var bad_ver = oversized;
    std.mem.writeInt(u32, bad_ver[21..25], (1 << 29), .little);
    try testing.expectError(error.UnsupportedVersion, webp.probe(&bad_ver));

    // Reject VP8X with reserved flags set.
    var bad_vp8x: [30]u8 = @splat(0);
    @memcpy(bad_vp8x[0..4], "RIFF");
    std.mem.writeInt(u32, bad_vp8x[4..8], 22, .little);
    @memcpy(bad_vp8x[8..12], "WEBP");
    @memcpy(bad_vp8x[12..16], "VP8X");
    std.mem.writeInt(u32, bad_vp8x[16..20], 10, .little);
    bad_vp8x[20] = 0x80; // reserved bit 7
    try testing.expectError(error.InvalidHeader, webp.probe(&bad_vp8x));
}

test "container probe detects VP8X animation and decode rejects animation cleanly" {
    var anim: [30]u8 = @splat(0);
    @memcpy(anim[0..4], "RIFF");
    std.mem.writeInt(u32, anim[4..8], 22, .little);
    @memcpy(anim[8..12], "WEBP");
    @memcpy(anim[12..16], "VP8X");
    std.mem.writeInt(u32, anim[16..20], 10, .little);
    anim[20] = 0x02; // animation flag
    anim[24] = 15; // width - 1 = 15 -> 16
    anim[27] = 7; // height - 1 = 7 -> 8

    const info = try webp.probe(&anim);
    try testing.expect(info.has_animation);
    try testing.expectEqual(@as(u32, 16), info.width);
    try testing.expectEqual(@as(u32, 8), info.height);

    var scratch_buf: [1024]u8 = undefined;
    var scratch = webp.ScratchArena.init(&scratch_buf);
    var out: [16 * 8 * 4]u8 = undefined;
    try testing.expectError(error.UnsupportedAnimation, webp.decodeRgba(&anim, &scratch, &out, 16 * 4, .{}));
}

test "LsbBitReader reads multi-width LSB fields and detects EOF on consume" {
    const bytes = [_]u8{ 0b10110100, 0b01101010 };
    var r = webp.bit_reader.LsbBitReader.init(&bytes);
    try testing.expectEqual(@as(u32, 0b100), try r.readBits(3));
    try testing.expectEqual(@as(u32, 0b10110), try r.readBits(5));
    try testing.expectEqual(@as(u32, 0b01101010), try r.readBits(8));
    // Peeking past EOF zero-pads safely, but consuming returns UnexpectedEof.
    try testing.expectEqual(@as(u32, 0), r.peekBits(8));
    try testing.expectError(error.UnexpectedEof, r.consumeBits(1));
}

test "VP8L Huffman table builds two-level (>8-bit) codes and rejects invalid Kraft sums" {
    var backing: [16 * 1024]u8 align(8) = undefined;
    var a = webp.ScratchArena.init(&backing);

    // 10-bit code lengths forming a complete binary tree (10 symbols: 1,2,3,4,5,6,7,8,9,9)
    // wait: 1/2+1/4+...+1/512 + 1/512 = 1 -> 10 symbols with lengths 1,2,3,4,5,6,7,8,9,9!
    const lens = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 9 };
    const tbl = try webp.vp8l_huffman.buildTable(&lens, &a);

    // Canonical code for symbol 8 (len 9) is 0b111111110 -> reversed LSB-first is 0b011111111.
    // Canonical code for symbol 9 (len 9) is 0b111111111 -> reversed LSB-first is 0b111111111.
    // Encode: sym0 (0, 1b), sym8 (0b011111111, 9b), sym9 (0b111111111, 9b) => 19 bits = 3 bytes
    // bits: 0 | 0 11111111 | 1 11111111
    // byte0 (bits 0..7): bit0=0, bits1..7=1 -> 0b11111110 = 0xFE (wait: sym8 rev is 0b011111111 => LSB=1..1, bit8=0!)
    // Let's construct with exact LSB bit packer:
    var packed_bits: u32 = 0;
    var bit_pos: u5 = 0;
    // sym0: code 0 (len 1) -> rev 0
    bit_pos += 1;
    // sym8: code 0x1FE (len 9) -> rev = 0x0FF (bits 0..7 = 1, bit 8 = 0)
    packed_bits |= (@as(u32, 0x0FF) << bit_pos);
    bit_pos += 9;
    // sym9: code 0x1FF (len 9) -> rev = 0x1FF
    packed_bits |= (@as(u32, 0x1FF) << bit_pos);

    const stream = [_]u8{
        @truncate(packed_bits),
        @truncate(packed_bits >> 8),
        @truncate(packed_bits >> 16),
    };
    var reader = webp.bit_reader.LsbBitReader.init(&stream);
    try testing.expectEqual(@as(u16, 0), try tbl.decode(&reader));
    try testing.expectEqual(@as(u16, 8), try tbl.decode(&reader));
    try testing.expectEqual(@as(u16, 9), try tbl.decode(&reader));

    // Over-subscribed tree must fail.
    const bad_over = [_]u8{ 1, 1, 1 };
    try testing.expectError(error.InvalidHuffmanTree, webp.vp8l_huffman.buildTable(&bad_over, &a));

    // Under-subscribed tree must fail.
    const bad_under = [_]u8{ 2, 2, 2 };
    try testing.expectError(error.InvalidHuffmanTree, webp.vp8l_huffman.buildTable(&bad_under, &a));
}

test "VP8L inverse transforms (subtract-green, color-indexing, predictor)" {
    // Subtract-green inverse adds green to R and B mod 256.
    var sg = [_]u32{0xff_10_20_f0};
    webp.vp8l_transforms.applySubtractGreenInverse(&sg);
    try testing.expectEqual(@as(u32, 0xff_30_20_10), sg[0]);

    // Color-indexing 2-bit packing (4 pixels per word, width = 5 -> packed_width = 2).
    const pal = [_]u32{ 0xff111111, 0xff222222, 0xff333333, 0xff444444 };
    var idx_px = [_]u32{
        // packed green byte: px0=0, px1=1, px2=2, px3=3 => 0b11_10_01_00 = 0xE4
        0x0000_E4_00,
        // packed green byte: px4=2 => 0x02
        0x0000_02_00,
        0,
        0,
        0,
    };
    const ci = webp.vp8l_transforms.Transform{
        .kind = .color_indexing,
        .bits = 2,
        .xsize = 5,
        .ysize = 1,
        .data = &pal,
        .color_table_size = 4,
    };
    webp.vp8l_transforms.applyColorIndexingInverse(&ci, &idx_px);
    try testing.expectEqualSlices(u32, &[_]u32{ pal[0], pal[1], pal[2], pal[3], pal[2] }, &idx_px);

    // Invalid predictor mode (>13) returns InvalidTransform.
    const bad_pred_data = [_]u32{0x0000_0e_00}; // mode 14 in green channel
    var ppx = [_]u32{ 0, 0, 0, 0 };
    const pt = webp.vp8l_transforms.Transform{
        .kind = .predictor,
        .bits = 2,
        .xsize = 2,
        .ysize = 2,
        .data = &bad_pred_data,
    };
    try testing.expectError(error.InvalidTransform, webp.vp8l_transforms.applyPredictorInverse(&pt, &ppx));
}

test "ALPH raw decoder supports all 4 filter modes (none, horizontal, vertical, gradient)" {
    const orig = [_]u8{
        10, 20, 35, 50,
        15, 30, 50, 75,
        25, 45, 70, 95,
    };
    var scratch_buf: [4096]u8 = undefined;
    var scratch = webp.ScratchArena.init(&scratch_buf);

    for (0..4) |f_idx| {
        const filter: webp.alph.FilterMethod = @fromBackingInt(@intCast(@as(u2, @intCast(f_idx))));
        var chunk: [1 + orig.len]u8 = undefined;
        chunk[0] = @as(u8, @intCast(f_idx)) << 2; // compression=0 (raw), filter=f_idx

        // Forward-filter `orig` into `chunk[1..]`.
        const w: usize = 4;
        const h: usize = 3;
        for (0..h) |y| {
            for (0..w) |x| {
                const cur = orig[y * w + x];
                const pred: u8 = switch (filter) {
                    .none => 0,
                    .horizontal => if (x > 0) orig[y * w + x - 1] else if (y > 0) orig[(y - 1) * w] else 0,
                    .vertical => if (y > 0) orig[(y - 1) * w + x] else if (x > 0) orig[x - 1] else 0,
                    .gradient => blk: {
                        if (x == 0 and y == 0) break :blk 0;
                        if (y == 0) break :blk orig[x - 1];
                        if (x == 0) break :blk orig[(y - 1) * w];
                        const p = @as(i32, orig[y * w + x - 1]) +
                            @as(i32, orig[(y - 1) * w + x]) -
                            @as(i32, orig[(y - 1) * w + x - 1]);
                        break :blk @intCast(std.math.clamp(p, 0, 255));
                    },
                };
                chunk[1 + y * w + x] = cur -% pred;
            }
        }

        const decoded = try webp.alph.decodeAlphaPlane(&chunk, 4, 3, &scratch);
        try testing.expectEqualSlices(u8, &orig, decoded);
        scratch.reset();
    }

    // Reserved header bits and compression methods must be rejected.
    try testing.expectError(error.InvalidAlphaChunk, webp.alph.decodeAlphaPlane(&.{0x40}, 1, 1, &scratch));
    try testing.expectError(error.InvalidAlphaChunk, webp.alph.decodeAlphaPlane(&.{0x02}, 1, 1, &scratch));
}

test "VP8 IDCT DC-only equivalence, WHT, and BT.601 YUV->RGB" {
    // Full IDCT with only DC coeff must match transformDcAdd exactly.
    var coeffs: [16]i16 = @splat(0);
    coeffs[0] = 123;
    var blk_full: [16]u8 = @splat(100);
    var blk_dc: [16]u8 = @splat(100);
    webp.vp8_predict.transformIdctAdd(&coeffs, &blk_full, 4);
    webp.vp8_predict.transformDcAdd(123, &blk_dc, 4);
    try testing.expectEqualSlices(u8, &blk_full, &blk_dc);

    // WHT with constant DC=16 -> all 16 subblocks receive (16 + 3) >> 3 = 2.
    var wht_in: [16]i16 = @splat(0);
    wht_in[0] = 16;
    var wht_out: [16]i16 = undefined;
    webp.vp8_predict.transformWht(&wht_in, &wht_out);
    for (wht_out) |v| try testing.expectEqual(@as(i16, 2), v);

    // BT.601 neutral black (16, 128, 128) -> (0, 0, 0) and white (235, 128, 128) -> (255, 255, 255).
    try testing.expectEqual(@as(u8, 0), webp.vp8_yuv.yuvToR(16, 128));
    try testing.expectEqual(@as(u8, 0), webp.vp8_yuv.yuvToG(16, 128, 128));
    try testing.expectEqual(@as(u8, 0), webp.vp8_yuv.yuvToB(16, 128));
    try testing.expectEqual(@as(u8, 255), webp.vp8_yuv.yuvToR(235, 128));
    try testing.expectEqual(@as(u8, 255), webp.vp8_yuv.yuvToG(235, 128, 128));
    try testing.expectEqual(@as(u8, 255), webp.vp8_yuv.yuvToB(235, 128));
}
