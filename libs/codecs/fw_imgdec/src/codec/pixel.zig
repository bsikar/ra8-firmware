//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pixel format conversion utilities for Gray8, RGB565, RGB888, and RGBA8888,
//! plus integer YCbCr -> RGB conversion matching ITU-T T.81 / JFIF.

const types = @import("types.zig");
const PixelFormat = types.PixelFormat;

/// Compute 8-bit luminance from RGB using stb_image's integer formula:
/// `((77 * R) + (150 * G) + (29 * B)) >> 8`.
pub fn rgbToGray8(r: u8, g: u8, b: u8) u8 {
    const acc: u32 = @as(u32, r) * 77 + @as(u32, g) * 150 + @as(u32, b) * 29;
    return @truncate(acc >> 8);
}

/// Pack 8-bit RGB into little-endian RGB565 (`RRRRRGGG_GGGBBBBB`).
pub fn rgbToRgb565(r: u8, g: u8, b: u8) u16 {
    const r5: u16 = @as(u16, r >> 3) << 11;
    const g6: u16 = @as(u16, g >> 2) << 5;
    const b5: u16 = @as(u16, b >> 3);
    return r5 | g6 | b5;
}

/// Write one RGBA pixel into `dst[idx * bpp ..]` in the requested `fmt`.
pub fn writeRgbaPixel(dst: []u8, idx: usize, fmt: PixelFormat, r: u8, g: u8, b: u8, a: u8) void {
    switch (fmt) {
        .gray8 => {
            dst[idx] = rgbToGray8(r, g, b);
        },
        .rgb565 => {
            const p = rgbToRgb565(r, g, b);
            const off = idx * 2;
            dst[off] = @truncate(p);
            dst[off + 1] = @truncate(p >> 8);
        },
        .rgb888 => {
            const off = idx * 3;
            dst[off] = r;
            dst[off + 1] = g;
            dst[off + 2] = b;
        },
        .rgba8888 => {
            const off = idx * 4;
            dst[off] = r;
            dst[off + 1] = g;
            dst[off + 2] = b;
            dst[off + 3] = a;
        },
    }
}

/// Write one grayscale pixel (with alpha) into `dst[idx * bpp ..]`.
pub fn writeGrayPixel(dst: []u8, idx: usize, fmt: PixelFormat, y: u8, a: u8) void {
    switch (fmt) {
        .gray8 => {
            dst[idx] = y;
        },
        .rgb565 => {
            const p = rgbToRgb565(y, y, y);
            const off = idx * 2;
            dst[off] = @truncate(p);
            dst[off + 1] = @truncate(p >> 8);
        },
        .rgb888 => {
            const off = idx * 3;
            dst[off] = y;
            dst[off + 1] = y;
            dst[off + 2] = y;
        },
        .rgba8888 => {
            const off = idx * 4;
            dst[off] = y;
            dst[off + 1] = y;
            dst[off + 2] = y;
            dst[off + 3] = a;
        },
    }
}

/// Clamp a signed integer to `[0, 255]`.
pub inline fn clampU8(v: i32) u8 {
    if (v <= 0) return 0;
    if (v >= 255) return 255;
    return @intCast(v);
}

/// ITU-T T.81 / JFIF YCbCr -> RGB integer conversion (16-bit fixed point).
pub fn ycbcrToRgb(y: u8, cb: u8, cr: u8) [3]u8 {
    const yy: i32 = @as(i32, y) << 16;
    const cbi: i32 = @as(i32, cb) - 128;
    const cri: i32 = @as(i32, cr) - 128;

    // 1.402 * 65536 = 91881
    // 0.344136 * 65536 = 22554
    // 0.714136 * 65536 = 46802
    // 1.772 * 65536 = 116130
    const r = (yy + 91881 * cri + 32768) >> 16;
    const g = (yy - 22554 * cbi - 46802 * cri + 32768) >> 16;
    const b = (yy + 116130 * cbi + 32768) >> 16;
    return .{ clampU8(r), clampU8(g), clampU8(b) };
}

test "codec pixel conversion writes gray8, rgb565, rgb888, and rgba8888 accurately" {
    const testing = @import("std").testing;
    try testing.expectEqual(@as(u8, 0), rgbToGray8(0, 0, 0));
    try testing.expectEqual(@as(u8, 255), rgbToGray8(255, 255, 255));
    try testing.expectEqual(@as(u16, 0xFFFF), rgbToRgb565(255, 255, 255));
    try testing.expectEqual(@as(u16, 0xF800), rgbToRgb565(255, 0, 0));

    var out: [4]u8 = @splat(0);
    writeRgbaPixel(&out, 0, .rgba8888, 10, 20, 30, 40);
    try testing.expectEqual([4]u8{ 10, 20, 30, 40 }, out);
    writeRgbaPixel(&out, 0, .rgb888, 1, 2, 3, 255);
    try testing.expectEqual([3]u8{ 1, 2, 3 }, out[0..3].*);
    writeRgbaPixel(&out, 0, .rgb565, 255, 0, 0, 255);
    try testing.expectEqual([2]u8{ 0x00, 0xF8 }, out[0..2].*);
}
