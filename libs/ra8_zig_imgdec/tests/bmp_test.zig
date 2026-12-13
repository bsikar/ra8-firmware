//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const imgdec = @import("ra8_zig_imgdec");
const ScratchArena = imgdec.ScratchArena;

fn writeU16LE(buf: []u8, off: usize, v: u16) void {
    buf[off] = @truncate(v);
    buf[off + 1] = @truncate(v >> 8);
}

fn writeU32LE(buf: []u8, off: usize, v: u32) void {
    buf[off] = @truncate(v);
    buf[off + 1] = @truncate(v >> 8);
    buf[off + 2] = @truncate(v >> 16);
    buf[off + 3] = @truncate(v >> 24);
}

fn writeI32LE(buf: []u8, off: usize, v: i32) void {
    writeU32LE(buf, off, @bitCast(v));
}

fn makeBmp24(w: u32, h: u32, top_down: bool, rgb: []const u8, out: []u8) usize {
    const row_stride = ((w * 3 + 3) / 4) * 4;
    const pixel_off: u32 = 54;
    const total = pixel_off + row_stride * h;
    @memset(out[0..total], 0);
    out[0] = 'B';
    out[1] = 'M';
    writeU32LE(out, 2, total);
    writeU32LE(out, 10, pixel_off);
    writeU32LE(out, 14, 40);
    writeI32LE(out, 18, @intCast(w));
    writeI32LE(out, 22, if (top_down) -@as(i32, @intCast(h)) else @as(i32, @intCast(h)));
    writeU16LE(out, 26, 1);
    writeU16LE(out, 28, 24);
    writeU32LE(out, 30, 0);

    for (0..h) |y| {
        const file_y = if (top_down) y else (h - 1 - y);
        const dst_row = out[pixel_off + file_y * row_stride ..];
        for (0..w) |x| {
            const src_i = (y * w + x) * 3;
            dst_row[x * 3 + 0] = rgb[src_i + 2]; // B
            dst_row[x * 3 + 1] = rgb[src_i + 1]; // G
            dst_row[x * 3 + 2] = rgb[src_i + 0]; // R
        }
    }
    return total;
}

test "BMP 24bpp bottom-up and top-down across all 4 pixel formats + padded stride" {
    const rgb = [_]u8{
        255, 0,  0,  0,   255, 0,   0,   0,   255,
        10,  20, 30, 200, 150, 100, 255, 255, 255,
    };
    var file_bu: [256]u8 = undefined;
    var file_td: [256]u8 = undefined;
    const len_bu = makeBmp24(3, 2, false, &rgb, &file_bu);
    const len_td = makeBmp24(3, 2, true, &rgb, &file_td);

    var scratch_buf: [4096]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    for ([_][]const u8{ file_bu[0..len_bu], file_td[0..len_td] }) |bmp_bytes| {
        try std.testing.expectEqual(@as(?imgdec.Format, .bmp), imgdec.sniff(bmp_bytes));
        const info = try imgdec.probe(bmp_bytes);
        try std.testing.expectEqual(@as(u32, 3), info.width);
        try std.testing.expectEqual(@as(u32, 2), info.height);
        try std.testing.expect(!info.has_alpha);

        // RGB888 tightly packed
        var dst_rgb: [18]u8 = undefined;
        const res = try imgdec.decode(bmp_bytes, &scratch, &dst_rgb, .{ .pixel_format = .rgb888 });
        try std.testing.expectEqual(@as(u32, 9), res.stride);
        try std.testing.expectEqual(@as(u32, 18), res.used_bytes);
        try std.testing.expectEqualSlices(u8, &rgb, &dst_rgb);

        // RGBA8888 with padded stride (16 bytes/row instead of 12)
        var dst_rgba: [32]u8 = @splat(0xAA);
        const res_a = try imgdec.decode(bmp_bytes, &scratch, &dst_rgba, .{
            .pixel_format = .rgba8888,
            .dst_stride = 16,
        });
        try std.testing.expectEqual(@as(u32, 16), res_a.stride);
        try std.testing.expectEqual(@as(u32, 255), dst_rgba[0]);
        try std.testing.expectEqual(@as(u32, 255), dst_rgba[3]);
        // Padding bytes untouched
        try std.testing.expectEqual(@as(u8, 0xAA), dst_rgba[12]);
        try std.testing.expectEqual(@as(u8, 10), dst_rgba[16]);

        // Gray8 matches stb_image integer luma
        var dst_g: [6]u8 = undefined;
        _ = try imgdec.decode(bmp_bytes, &scratch, &dst_g, .{ .pixel_format = .gray8 });
        try std.testing.expectEqual(imgdec.pixel.rgbToGray8(255, 0, 0), dst_g[0]);
        try std.testing.expectEqual(imgdec.pixel.rgbToGray8(0, 255, 0), dst_g[1]);
        try std.testing.expectEqual(imgdec.pixel.rgbToGray8(255, 255, 255), dst_g[5]);

        // RGB565 little-endian
        var dst_565: [12]u8 = undefined;
        _ = try imgdec.decode(bmp_bytes, &scratch, &dst_565, .{ .pixel_format = .rgb565 });
        const red565 = @as(u16, dst_565[0]) | (@as(u16, dst_565[1]) << 8);
        const green565 = @as(u16, dst_565[2]) | (@as(u16, dst_565[3]) << 8);
        const blue565 = @as(u16, dst_565[4]) | (@as(u16, dst_565[5]) << 8);
        try std.testing.expectEqual(@as(u16, 0xF800), red565);
        try std.testing.expectEqual(@as(u16, 0x07E0), green565);
        try std.testing.expectEqual(@as(u16, 0x001F), blue565);
    }
}

test "BMP 1bpp, 4bpp, 8bpp paletted and OS/2 BITMAPCOREHEADER" {
    var scratch_buf: [4096]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    // 1bpp 4x1 top-down: pixels = [1, 0, 1, 0] -> byte 0xA0
    var b1: [128]u8 = @splat(0);
    b1[0] = 'B';
    b1[1] = 'M';
    writeU32LE(&b1, 2, 66);
    writeU32LE(&b1, 10, 62); // 14 + 40 + 2*4
    writeU32LE(&b1, 14, 40);
    writeI32LE(&b1, 18, 4);
    writeI32LE(&b1, 22, -1);
    writeU16LE(&b1, 26, 1);
    writeU16LE(&b1, 28, 1);
    // Palette: [0] = blue (255,0,0 in BGR), [1] = red (0,0,255 in BGR)
    b1[54] = 255;
    b1[60] = 255;
    b1[62] = 0xA0;

    var dst: [16]u8 = undefined;
    _ = try imgdec.decode(b1[0..66], &scratch, &dst, .{ .pixel_format = .rgba8888 });
    try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 255, 0, 0, 255, 255, 255, 0, 0, 255, 0, 0, 255, 255 }, &dst);

    // OS/2 BITMAPCOREHEADER (12 bytes) 2x1 8bpp with 3-byte BGR palette
    var core: [128]u8 = @splat(0);
    core[0] = 'B';
    core[1] = 'M';
    const pal_off: usize = 14 + 12;
    const px_off: u32 = @intCast(pal_off + 2 * 3);
    writeU32LE(&core, 2, px_off + 4);
    writeU32LE(&core, 10, px_off);
    writeU32LE(&core, 14, 12);
    writeU16LE(&core, 18, 2);
    writeU16LE(&core, 20, 1);
    writeU16LE(&core, 22, 1);
    writeU16LE(&core, 24, 8);
    // Entry 0: BGR=(10,20,30), Entry 1: BGR=(40,50,60)
    core[pal_off + 0] = 10;
    core[pal_off + 1] = 20;
    core[pal_off + 2] = 30;
    core[pal_off + 3] = 40;
    core[pal_off + 4] = 50;
    core[pal_off + 5] = 60;
    core[px_off + 0] = 1;
    core[px_off + 1] = 0;

    var dst2: [6]u8 = undefined;
    _ = try imgdec.decode(core[0 .. px_off + 4], &scratch, &dst2, .{ .pixel_format = .rgb888 });
    try std.testing.expectEqualSlices(u8, &.{ 60, 50, 40, 30, 20, 10 }, &dst2);
}

test "BMP 16bpp BI_BITFIELDS (RGB565) and 32bpp BI_RGB alpha detection" {
    var scratch_buf: [4096]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    // 16bpp BI_BITFIELDS RGB565 2x1 top-down
    var bf: [128]u8 = @splat(0);
    bf[0] = 'B';
    bf[1] = 'M';
    writeU32LE(&bf, 2, 70);
    writeU32LE(&bf, 10, 66); // 14 + 40 + 12
    writeU32LE(&bf, 14, 40);
    writeI32LE(&bf, 18, 2);
    writeI32LE(&bf, 22, -1);
    writeU16LE(&bf, 26, 1);
    writeU16LE(&bf, 28, 16);
    writeU32LE(&bf, 30, 3); // BI_BITFIELDS
    writeU32LE(&bf, 54, 0xF800);
    writeU32LE(&bf, 58, 0x07E0);
    writeU32LE(&bf, 62, 0x001F);
    writeU16LE(&bf, 66, 0xF800); // pure red
    writeU16LE(&bf, 68, 0x07E0); // pure green

    var dst: [6]u8 = undefined;
    _ = try imgdec.decode(bf[0..70], &scratch, &dst, .{ .pixel_format = .rgb888 });
    try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 0, 255, 0 }, &dst);

    // 32bpp BI_RGB: all-zero alpha -> opaque 255 & had_alpha=false
    var b32: [64]u8 = @splat(0);
    b32[0] = 'B';
    b32[1] = 'M';
    writeU32LE(&b32, 2, 62);
    writeU32LE(&b32, 10, 54);
    writeU32LE(&b32, 14, 40);
    writeI32LE(&b32, 18, 2);
    writeI32LE(&b32, 22, -1);
    writeU16LE(&b32, 26, 1);
    writeU16LE(&b32, 28, 32);
    b32[54] = 10;
    b32[55] = 20;
    b32[56] = 30;
    b32[57] = 0;
    b32[58] = 40;
    b32[59] = 50;
    b32[60] = 60;
    b32[61] = 0;

    var dst32: [8]u8 = undefined;
    const r1 = try imgdec.decode(b32[0..62], &scratch, &dst32, .{ .pixel_format = .rgba8888 });
    try std.testing.expect(!r1.had_alpha);
    try std.testing.expectEqualSlices(u8, &.{ 30, 20, 10, 255, 60, 50, 40, 255 }, &dst32);

    // Non-zero alpha on pixel 1 -> had_alpha=true and alpha preserved
    b32[61] = 128;
    const r2 = try imgdec.decode(b32[0..62], &scratch, &dst32, .{ .pixel_format = .rgba8888 });
    try std.testing.expect(r2.had_alpha);
    try std.testing.expectEqualSlices(u8, &.{ 30, 20, 10, 0, 60, 50, 40, 128 }, &dst32);
}

test "BMP RLE8 and RLE4 decoding" {
    var scratch_buf: [4096]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    // 4x2 RLE8 bottom-up:
    // bottom row (y=1): 3x idx 1, 1x idx 2, EOL
    // top row (y=0): absolute 3 bytes [2, 1, 0] + pad byte 0, 1x idx 1, EOB
    var rle8: [128]u8 = @splat(0);
    rle8[0] = 'B';
    rle8[1] = 'M';
    const px_off: usize = 54 + 3 * 4;
    writeU32LE(&rle8, 10, @intCast(px_off));
    writeU32LE(&rle8, 14, 40);
    writeI32LE(&rle8, 18, 4);
    writeI32LE(&rle8, 22, 2);
    writeU16LE(&rle8, 26, 1);
    writeU16LE(&rle8, 28, 8);
    writeU32LE(&rle8, 30, 1); // BI_RLE8
    writeU32LE(&rle8, 46, 3);
    // Palette: 0=black, 1=red (BGR 0,0,255), 2=green (BGR 0,255,0)
    rle8[54 + 4 + 2] = 255;
    rle8[54 + 8 + 1] = 255;
    const stream = [_]u8{
        3, 1, 1, 2, 0, 0, // row y=1: R, R, R, G
        0, 3, 2, 1, 0, 0, // abs 3: G, R, K (+pad)
        1, 1, 0, 1, // R + EOB
    };
    @memcpy(rle8[px_off .. px_off + stream.len], &stream);
    writeU32LE(&rle8, 2, @intCast(px_off + stream.len));

    var dst: [24]u8 = undefined;
    _ = try imgdec.decode(rle8[0 .. px_off + stream.len], &scratch, &dst, .{ .pixel_format = .rgb888 });
    // Top row y=0: G, R, K, R
    try std.testing.expectEqualSlices(u8, &.{ 0, 255, 0, 255, 0, 0, 0, 0, 0, 255, 0, 0 }, dst[0..12]);
    // Bottom row y=1: R, R, R, G
    try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 255, 0, 0, 255, 0, 0, 0, 255, 0 }, dst[12..24]);

    // 4x1 RLE4 bottom-up: run of 4 alternating 1,2 -> [1, 2, 1, 2], EOB
    var rle4: [128]u8 = @splat(0);
    rle4[0] = 'B';
    rle4[1] = 'M';
    writeU32LE(&rle4, 10, @intCast(px_off));
    writeU32LE(&rle4, 14, 40);
    writeI32LE(&rle4, 18, 4);
    writeI32LE(&rle4, 22, 1);
    writeU16LE(&rle4, 26, 1);
    writeU16LE(&rle4, 28, 4);
    writeU32LE(&rle4, 30, 2); // BI_RLE4
    writeU32LE(&rle4, 46, 3);
    rle4[54 + 4 + 2] = 255;
    rle4[54 + 8 + 1] = 255;
    const s4 = [_]u8{ 4, 0x12, 0, 1 };
    @memcpy(rle4[px_off .. px_off + s4.len], &s4);
    var dst4: [12]u8 = undefined;
    _ = try imgdec.decode(rle4[0 .. px_off + s4.len], &scratch, &dst4, .{ .pixel_format = .rgb888 });
    try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 0, 255, 0, 255, 0, 0, 0, 255, 0 }, &dst4);
}

test "BMP corruption and negative cases" {
    var scratch_buf: [4096]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);
    var dst: [64]u8 = undefined;

    // MIN_INT32 height must not panic
    var bad: [64]u8 = @splat(0);
    bad[0] = 'B';
    bad[1] = 'M';
    writeU32LE(&bad, 10, 54);
    writeU32LE(&bad, 14, 40);
    writeI32LE(&bad, 18, 2);
    writeI32LE(&bad, 22, std.math.minInt(i32));
    writeU16LE(&bad, 26, 1);
    writeU16LE(&bad, 28, 24);
    try std.testing.expectError(error.InvalidDimensions, imgdec.decode(&bad, &scratch, &dst, .{}));

    // Destination too small
    const rgb = [_]u8{ 1, 2, 3, 4, 5, 6 };
    var valid: [128]u8 = undefined;
    const vlen = makeBmp24(2, 1, true, &rgb, &valid);
    var tiny_dst: [2]u8 = undefined;
    try std.testing.expectError(error.DestinationTooSmall, imgdec.decode(valid[0..vlen], &scratch, &tiny_dst, .{ .pixel_format = .rgb888 }));

    // Truncated pixel data
    try std.testing.expectError(error.TruncatedData, imgdec.decode(valid[0 .. vlen - 2], &scratch, &dst, .{ .pixel_format = .rgb888 }));
}
