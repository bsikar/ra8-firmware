//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-allocation UYVY422->RGB565 converter and real-time visual effects
//! for the EK-RA8D2 photo_booth application.

const std = @import("std");

pub const k_cam_w: u16 = 640;
pub const k_cam_h: u16 = 480;
pub const k_cam_stride: usize = @as(usize, k_cam_w) * 2;
pub const k_uyvy_frame_bytes: usize = k_cam_stride * @as(usize, k_cam_h);

pub const Effect = enum(u8) {
    normal = 0,
    grayscale = 1,
    sepia = 2,
    invert = 3,
    mirror = 4,
    posterize = 5,
    bayer_dither = 6,
    frame_border = 7,

    pub const count: usize = 8;

    pub fn next(self: Effect) Effect {
        const raw: u8 = @backingInt(self);
        return @fromBackingInt(@intCast((raw + 1) % count));
    }

    pub fn label(self: Effect) [*:0]const u8 {
        return switch (self) {
            .normal => "NORMAL",
            .grayscale => "GRAYSCALE",
            .sepia => "SEPIA",
            .invert => "INVERT",
            .mirror => "MIRROR",
            .posterize => "POSTERIZE",
            .bayer_dither => "DITHER",
            .frame_border => "FRAME",
        };
    }
};

pub const Rgb = struct {
    r: u8,
    g: u8,
    b: u8,
};

const k_bayer4 = [4][4]i16{
    .{ -8, 4, -5, 7 },
    .{ 8, -4, 11, -1 },
    .{ -6, 6, -7, 5 },
    .{ 10, -2, 9, -3 },
};

fn clampU8(v: i32) u8 {
    if (v <= 0) return 0;
    if (v >= 255) return 255;
    return @intCast(v);
}

/// Convert limited-range BT.601 YCbCr tuple to clamped 8-bit RGB.
pub fn yuvToRgb(y: u8, cb: u8, cr: u8) Rgb {
    const c: i32 = @as(i32, y) - 16;
    const d: i32 = @as(i32, cb) - 128;
    const e: i32 = @as(i32, cr) - 128;
    const r = (298 * c + 409 * e + 128) >> 8;
    const g = (298 * c - 100 * d - 208 * e + 128) >> 8;
    const b = (298 * c + 516 * d + 128) >> 8;
    return .{ .r = clampU8(r), .g = clampU8(g), .b = clampU8(b) };
}

/// Pack 8-bit RGB into little-endian RGB565.
pub fn rgbTo565(rgb: Rgb) u16 {
    const r5: u16 = @as(u16, rgb.r >> 3) << 11;
    const g6: u16 = @as(u16, rgb.g >> 2) << 5;
    const b5: u16 = @as(u16, rgb.b >> 3);
    return r5 | g6 | b5;
}

/// Apply a selectable pixel effect to one RGB pixel at coordinate `(x, y)`.
pub fn applyPixelEffect(rgb: Rgb, effect: Effect, x: u16, y: u16, w: u16, h: u16) Rgb {
    return switch (effect) {
        .normal, .mirror => rgb,
        .grayscale => blk: {
            const luma: u8 = @intCast((@as(u32, rgb.r) * 77 + @as(u32, rgb.g) * 150 + @as(u32, rgb.b) * 29) >> 8);
            break :blk .{ .r = luma, .g = luma, .b = luma };
        },
        .sepia => blk: {
            const sr = (@as(u32, rgb.r) * 101 + @as(u32, rgb.g) * 197 + @as(u32, rgb.b) * 48) >> 8;
            const sg = (@as(u32, rgb.r) * 89 + @as(u32, rgb.g) * 176 + @as(u32, rgb.b) * 43) >> 8;
            const sb = (@as(u32, rgb.r) * 70 + @as(u32, rgb.g) * 137 + @as(u32, rgb.b) * 34) >> 8;
            break :blk .{ .r = clampU8(@intCast(sr)), .g = clampU8(@intCast(sg)), .b = clampU8(@intCast(sb)) };
        },
        .invert => .{ .r = 255 - rgb.r, .g = 255 - rgb.g, .b = 255 - rgb.b },
        .posterize => .{ .r = rgb.r & 0xC0, .g = rgb.g & 0xC0, .b = rgb.b & 0xC0 },
        .bayer_dither => blk: {
            const delta: i32 = k_bayer4[y & 3][x & 3] * 2;
            break :blk .{
                .r = clampU8(@as(i32, rgb.r) + delta),
                .g = clampU8(@as(i32, rgb.g) + delta),
                .b = clampU8(@as(i32, rgb.b) + delta),
            };
        },
        .frame_border => blk: {
            const border: u16 = 8;
            if (x < border or y < border or (x +| border) >= w or (y +| border) >= h) {
                break :blk .{ .r = 240, .g = 225, .b = 180 };
            }
            break :blk rgb;
        },
    };
}

/// Sample one UYVY422 pixel at `(src_x, src_y)` from `src`.
pub fn sampleUyvyRgb(src: []const u8, stride: usize, src_x: u16, src_y: u16) Rgb {
    const pair_x: usize = @as(usize, src_x & ~@as(u16, 1));
    const off: usize = @as(usize, src_y) * stride + pair_x * 2;
    const cb = src[off];
    const y0 = src[off + 1];
    const cr = src[off + 2];
    const y1 = src[off + 3];
    const y = if ((src_x & 1) == 0) y0 else y1;
    return yuvToRgb(y, cb, cr);
}

/// Render an UYVY422 source frame into an RGB565 destination viewport with nearest-neighbor
/// scaling and the active effect.
fn uyvyMinRowBytes(width: u16) usize {
    const pairs: usize = (@as(usize, width) + 1) / 2;
    return pairs * 4;
}

fn checkedSurfaceSize(height: u16, stride: usize, row_elems: usize) ?usize {
    const rows_off = std.math.mul(usize, @as(usize, height - 1), stride) catch return null;
    return std.math.add(usize, rows_off, row_elems) catch null;
}

pub fn renderUyvyToRgb565(
    src: []const u8,
    src_w: u16,
    src_h: u16,
    src_stride: usize,
    dst: []u16,
    dst_w: u16,
    dst_h: u16,
    dst_stride_px: usize,
    effect: Effect,
) void {
    if (src_w == 0 or src_h == 0 or dst_w == 0 or dst_h == 0) return;
    const src_needed = checkedSurfaceSize(src_h, src_stride, uyvyMinRowBytes(src_w)) orelse return;
    const dst_needed = checkedSurfaceSize(dst_h, dst_stride_px, @as(usize, dst_w)) orelse return;
    if (src.len < src_needed or dst.len < dst_needed) return;
    for (0..dst_h) |dy| {
        const sy: u16 = @intCast((dy * src_h) / dst_h);
        const row_off = dy * dst_stride_px;
        for (0..dst_w) |dx| {
            const mapped_dx: usize = if (effect == .mirror) (dst_w - 1 - dx) else dx;
            const sx: u16 = @intCast((mapped_dx * src_w) / dst_w);
            const raw_rgb = sampleUyvyRgb(src, src_stride, sx, sy);
            const fx_rgb = applyPixelEffect(raw_rgb, effect, @intCast(dx), @intCast(dy), dst_w, dst_h);
            dst[row_off + dx] = rgbTo565(fx_rgb);
        }
    }
}

/// Write an effected UYVY422 buffer (used when encoding still/video JPEGs with effects baked in).
pub fn applyEffectToUyvy(src: []const u8, dst: []u8, width: u16, height: u16, stride: usize, effect: Effect) void {
    if (width == 0 or height == 0) return;
    const src_needed = checkedSurfaceSize(height, stride, uyvyMinRowBytes(width)) orelse return;
    const dst_needed = checkedSurfaceSize(height, stride, @as(usize, width) * 2) orelse return;
    if (src.len < src_needed or dst.len < dst_needed) return;
    for (0..height) |y| {
        const row_base = y * stride;
        var x: usize = 0;
        while (x + 1 < width) : (x += 2) {
            const sx0: u16 = if (effect == .mirror) @intCast(width - 1 - x) else @intCast(x);
            const sx1: u16 = if (effect == .mirror) @intCast(width - 2 - x) else @intCast(x + 1);
            const r0 = applyPixelEffect(sampleUyvyRgb(src, stride, sx0, @intCast(y)), effect, @intCast(x), @intCast(y), width, height);
            const r1 = applyPixelEffect(sampleUyvyRgb(src, stride, sx1, @intCast(y)), effect, @intCast(x + 1), @intCast(y), width, height);
            const out_off = row_base + x * 2;
            dst[out_off + 0] = rgbToCb(r0, r1);
            dst[out_off + 1] = rgbToY(r0);
            dst[out_off + 2] = rgbToCr(r0, r1);
            dst[out_off + 3] = rgbToY(r1);
        }
    }
}

fn rgbToY(rgb: Rgb) u8 {
    const y = ((66 * @as(i32, rgb.r) + 129 * @as(i32, rgb.g) + 25 * @as(i32, rgb.b) + 128) >> 8) + 16;
    return clampU8(y);
}

fn rgbToCb(r0: Rgb, r1: Rgb) u8 {
    const r = (@as(i32, r0.r) + @as(i32, r1.r)) >> 1;
    const g = (@as(i32, r0.g) + @as(i32, r1.g)) >> 1;
    const b = (@as(i32, r0.b) + @as(i32, r1.b)) >> 1;
    return clampU8(((-38 * r - 74 * g + 112 * b + 128) >> 8) + 128);
}

fn rgbToCr(r0: Rgb, r1: Rgb) u8 {
    const r = (@as(i32, r0.r) + @as(i32, r1.r)) >> 1;
    const g = (@as(i32, r0.g) + @as(i32, r1.g)) >> 1;
    const b = (@as(i32, r0.b) + @as(i32, r1.b)) >> 1;
    return clampU8(((112 * r - 94 * g - 18 * b + 128) >> 8) + 128);
}

/// Generate a deterministic animated UYVY422 color-bar test frame when no sensor is attached.
pub fn fillTestPatternUyvy(dst: []u8, width: u16, height: u16, stride: usize, tick: u32) void {
    if (width == 0 or height == 0) return;
    const needed = checkedSurfaceSize(height, stride, @as(usize, width) * 2) orelse return;
    if (dst.len < needed) return;
    const tick_y: u64 = (@as(u64, tick) * 2) % height;
    const tick_x: u64 = (@as(u64, tick) * 4) % 160;
    for (0..height) |y| {
        const row = y * stride;
        const phase_y: usize = @intCast((@as(u64, y) + tick_y) % height);
        const luma: u8 = @intCast(40 + ((phase_y * 180) / height));
        var x: usize = 0;
        while (x + 1 < width) : (x += 2) {
            const band = ((@as(u64, x) + tick_x) / 40) % 4;
            const cb: u8 = switch (band) {
                0 => 90,
                1 => 165,
                2 => 65,
                else => 190,
            };
            const cr: u8 = switch (band) {
                0 => 190,
                1 => 80,
                2 => 140,
                else => 115,
            };
            const off = row + x * 2;
            dst[off + 0] = cb;
            dst[off + 1] = luma;
            dst[off + 2] = cr;
            dst[off + 3] = luma;
        }
    }
}
