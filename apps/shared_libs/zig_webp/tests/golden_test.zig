//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Golden corpus parity tests comparing zig_webp bit-for-bit against
//! Pillow/libwebp RGBA ground-truth SHA-256 digests across VP8L, VP8,
//! VP8X+ALPH+EXIF+ICCP, RGB888 output, padded strides, and sub-region crop decode.

const std = @import("std");
const testing = std.testing;
const webp = @import("zig_webp");
const fixtures = @import("golden_fixtures.zig");

const Sha256 = std.crypto.hash.sha2.Sha256;

var g_scratch: [512 * 1024]u8 align(16) = undefined;
var g_out: [128 * 128 * 4]u8 = undefined;
var g_out2: [128 * 128 * 4]u8 = undefined;

test "all golden fixtures match libwebp RGBA SHA-256 bit-for-bit" {
    for (fixtures.cases) |tc| {
        const info = try webp.probe(tc.data);
        try testing.expectEqual(tc.width, info.width);
        try testing.expectEqual(tc.height, info.height);
        try testing.expectEqual(tc.format, info.format);
        try testing.expectEqual(tc.has_alpha, info.has_alpha);

        const rec = webp.recommendedScratchBytes(info);
        try testing.expect(rec <= g_scratch.len);

        var scratch = webp.ScratchArena.init(g_scratch[0..rec]);
        const stride: usize = tc.width * 4;
        const needed: usize = tc.height * stride;
        const dst = g_out[0..needed];
        @memset(dst, 0xCC);

        const dec_info = try webp.decodeRgba(tc.data, &scratch, dst, stride, .{});
        try testing.expectEqual(tc.width, dec_info.width);
        try testing.expectEqual(tc.height, dec_info.height);
        try testing.expectEqual(@as(usize, 0), scratch.offset);
        try testing.expect(scratch.high_water <= rec);

        var digest: [32]u8 = undefined;
        Sha256.hash(dst, &digest, .{});
        if (!std.mem.eql(u8, &tc.rgba_sha256, &digest)) {
            std.debug.print("MISMATCH on golden case '{s}' ({d}x{d}, {s})\n", .{
                tc.name, tc.width, tc.height, @tagName(tc.format),
            });
            return error.TestExpectedEqual;
        }
    }
}

test "RGB888 decode matches RGBA8888 RGB channels on all golden fixtures" {
    for (fixtures.cases) |tc| {
        var scratch = webp.ScratchArena.init(&g_scratch);
        const rgba_stride: usize = tc.width * 4;
        const rgba_len: usize = tc.height * rgba_stride;
        _ = try webp.decodeRgba(tc.data, &scratch, g_out[0..rgba_len], rgba_stride, .{});

        const rgb_stride: usize = tc.width * 3;
        const rgb_len: usize = tc.height * rgb_stride;
        _ = try webp.decodeRgb(tc.data, &scratch, g_out2[0..rgb_len], rgb_stride, .{});

        const total_px: usize = @as(usize, tc.width) * @as(usize, tc.height);
        for (0..total_px) |i| {
            try testing.expectEqual(g_out[i * 4 + 0], g_out2[i * 3 + 0]);
            try testing.expectEqual(g_out[i * 4 + 1], g_out2[i * 3 + 1]);
            try testing.expectEqual(g_out[i * 4 + 2], g_out2[i * 3 + 2]);
        }
    }
}

test "region and scanline crop decode matches full frame across VP8L, VP8, and VP8X+ALPH" {
    const region_cases = [_]struct {
        data: []const u8,
        reg: webp.Region,
    }{
        // Odd sub-region inside VP8L with transforms/alpha
        .{ .data = &fixtures.lossless_rich_48x36_data, .reg = .{ .x = 7, .y = 5, .width = 19, .height = 13 } },
        // Single scanline strip inside VP8L palette image
        .{ .data = &fixtures.lossless_pal_4bit_data, .reg = .{ .x = 0, .y = 9, .width = 27, .height = 1 } },
        // Odd sub-region inside VP8 lossy image
        .{ .data = &fixtures.lossy_complex_48x36_data, .reg = .{ .x = 5, .y = 7, .width = 23, .height = 17 } },
        // Single scanline strip inside odd-dimension VP8 lossy image
        .{ .data = &fixtures.lossy_odd_17x13_data, .reg = .{ .x = 3, .y = 6, .width = 11, .height = 1 } },
        // Sub-region inside VP8X + ALPH + VP8 image
        .{ .data = &fixtures.lossy_vp8x_alph_32x24_data, .reg = .{ .x = 9, .y = 4, .width = 15, .height = 11 } },
    };

    for (region_cases) |rc| {
        var scratch = webp.ScratchArena.init(&g_scratch);
        const info = try webp.probe(rc.data);
        const full_stride: usize = info.width * 4;
        const full_len: usize = info.height * full_stride;
        _ = try webp.decodeRgba(rc.data, &scratch, g_out[0..full_len], full_stride, .{});

        // Use a padded stride (+7 bytes) to verify padding bytes are preserved.
        const reg_stride: usize = rc.reg.width * 4 + 7;
        const reg_len: usize = rc.reg.height * reg_stride;
        @memset(g_out2[0..reg_len], 0x5A);
        _ = try webp.decodeRgba(rc.data, &scratch, g_out2[0..reg_len], reg_stride, .{
            .region = rc.reg,
        });

        for (0..rc.reg.height) |dy| {
            const full_row_off = (@as(usize, rc.reg.y) + dy) * full_stride + @as(usize, rc.reg.x) * 4;
            const reg_row_off = dy * reg_stride;
            try testing.expectEqualSlices(
                u8,
                g_out[full_row_off .. full_row_off + rc.reg.width * 4],
                g_out2[reg_row_off .. reg_row_off + rc.reg.width * 4],
            );
            for (0..7) |pad_i| {
                try testing.expectEqual(@as(u8, 0x5A), g_out2[reg_row_off + rc.reg.width * 4 + pad_i]);
            }
        }
    }
}

test "VP8X metadata flags (EXIF, ICCP, ALPH) are surfaced by probe" {
    const info = try webp.probe(&fixtures.lossy_vp8x_alph_32x24_data);
    try testing.expectEqual(@as(u32, 32), info.width);
    try testing.expectEqual(@as(u32, 24), info.height);
    try testing.expectEqual(webp.Format.vp8, info.format);
    try testing.expect(info.has_alpha);
    try testing.expect(info.has_exif);
    try testing.expect(info.has_iccp);
    try testing.expect(!info.has_animation);
}
