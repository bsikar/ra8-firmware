//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! VP8L lossless inverse transforms:
//! - Predictor (modes 0..13)
//! - Cross-Color (green->red, green->blue, red->blue)
//! - Subtract-Green
//! - Color-Indexing (palette + 1/2/4/8-bit pixel unpacking)

const std = @import("std");

pub const TransformError = error{
    InvalidTransform,
};

pub const TransformType = enum(u2) {
    predictor = 0,
    color = 1,
    subtract_green = 2,
    color_indexing = 3,
};

pub const Transform = struct {
    kind: TransformType,
    bits: u5 = 0,
    xsize: u32 = 0,
    ysize: u32 = 0,
    data: []const u32 = &.{},
    color_table_size: u32 = 0,
};

pub fn subsampleSize(size: u32, bits: u5) u32 {
    const add: u32 = (@as(u32, 1) << bits) - 1;
    return (size + add) >> bits;
}

pub inline fn addPixels(a: u32, b: u32) u32 {
    const a_a: u8 = @truncate(a >> 24);
    const a_r: u8 = @truncate(a >> 16);
    const a_g: u8 = @truncate(a >> 8);
    const a_b: u8 = @truncate(a);
    const b_a: u8 = @truncate(b >> 24);
    const b_r: u8 = @truncate(b >> 16);
    const b_g: u8 = @truncate(b >> 8);
    const b_b: u8 = @truncate(b);
    return (@as(u32, a_a +% b_a) << 24) |
        (@as(u32, a_r +% b_r) << 16) |
        (@as(u32, a_g +% b_g) << 8) |
        @as(u32, a_b +% b_b);
}

inline fn average2(a: u32, b: u32) u32 {
    return (((a ^ b) & 0xfefefefe) >> 1) + (a & b);
}

inline fn clampByte(v: i32) u8 {
    if (v < 0) return 0;
    if (v > 255) return 255;
    return @intCast(v);
}

inline fn clampAddSubtractFull(a: u32, b: u32, c: u32) u32 {
    var out: u32 = 0;
    inline for (.{ 0, 8, 16, 24 }) |shift| {
        const va: i32 = @intCast((a >> shift) & 0xff);
        const vb: i32 = @intCast((b >> shift) & 0xff);
        const vc: i32 = @intCast((c >> shift) & 0xff);
        out |= @as(u32, clampByte(va + vb - vc)) << shift;
    }
    return out;
}

inline fn clampAddSubtractHalf(a: u32, b: u32) u32 {
    var out: u32 = 0;
    inline for (.{ 0, 8, 16, 24 }) |shift| {
        const va: i32 = @intCast((a >> shift) & 0xff);
        const vb: i32 = @intCast((b >> shift) & 0xff);
        out |= @as(u32, clampByte(va + @divTrunc(va - vb, 2))) << shift;
    }
    return out;
}

inline fn selectPredictor(left: u32, top: u32, top_left: u32) u32 {
    var p_left: i32 = 0;
    var p_top: i32 = 0;
    inline for (.{ 0, 8, 16, 24 }) |shift| {
        const l: i32 = @intCast((left >> shift) & 0xff);
        const t: i32 = @intCast((top >> shift) & 0xff);
        const tl: i32 = @intCast((top_left >> shift) & 0xff);
        const p = l + t - tl;
        const dl = p - l;
        const dt = p - t;
        p_left += if (dl < 0) -dl else dl;
        p_top += if (dt < 0) -dt else dt;
    }
    return if (p_left <= p_top) left else top;
}

fn predictPixel(mode: u8, left: u32, top: u32, top_left: u32, top_right: u32) TransformError!u32 {
    return switch (mode) {
        0 => 0xff000000,
        1 => left,
        2 => top,
        3 => top_right,
        4 => top_left,
        5 => average2(average2(left, top_right), top),
        6 => average2(left, top_left),
        7 => average2(left, top),
        8 => average2(top_left, top),
        9 => average2(top, top_right),
        10 => average2(average2(left, top_left), average2(top, top_right)),
        11 => selectPredictor(left, top, top_left),
        12 => clampAddSubtractFull(left, top, top_left),
        13 => clampAddSubtractHalf(average2(left, top), top_left),
        else => error.InvalidTransform,
    };
}

pub fn applyPredictorInverse(t: *const Transform, pixels: []u32) TransformError!void {
    const w = t.xsize;
    const h = t.ysize;
    if (w == 0 or h == 0) return;

    const tiles_per_row = subsampleSize(w, t.bits);

    pixels[0] = addPixels(pixels[0], 0xff000000);
    for (1..w) |x| {
        pixels[x] = addPixels(pixels[x], pixels[x - 1]);
    }

    for (1..h) |y| {
        const row_off = y * w;
        const prev_off = (y - 1) * w;
        pixels[row_off] = addPixels(pixels[row_off], pixels[prev_off]);

        const tile_row = (@as(u32, @intCast(y)) >> t.bits) * tiles_per_row;
        for (1..w) |x| {
            const tile_idx = tile_row + (@as(u32, @intCast(x)) >> t.bits);
            const mode: u8 = @truncate((t.data[tile_idx] >> 8) & 0xff);
            const left = pixels[row_off + x - 1];
            const top = pixels[prev_off + x];
            const top_left = pixels[prev_off + x - 1];
            const top_right = pixels[prev_off + x + 1];
            const pred = try predictPixel(mode, left, top, top_left, top_right);
            pixels[row_off + x] = addPixels(pixels[row_off + x], pred);
        }
    }
}

inline fn colorTransformDelta(t_val: i8, c_val: i8) i32 {
    return (@as(i32, t_val) * @as(i32, c_val)) >> 5;
}

pub fn applyColorInverse(t: *const Transform, pixels: []u32) void {
    const w = t.xsize;
    const h = t.ysize;
    const tiles_per_row = subsampleSize(w, t.bits);

    for (0..h) |y| {
        const row_off = y * w;
        const tile_row = (@as(u32, @intCast(y)) >> t.bits) * tiles_per_row;
        for (0..w) |x| {
            const tile_idx = tile_row + (@as(u32, @intCast(x)) >> t.bits);
            const m = t.data[tile_idx];
            const g_to_r: i8 = @bitCast(@as(u8, @truncate(m)));
            const g_to_b: i8 = @bitCast(@as(u8, @truncate(m >> 8)));
            const r_to_b: i8 = @bitCast(@as(u8, @truncate(m >> 16)));

            const argb = pixels[row_off + x];
            const g_u8: u8 = @truncate(argb >> 8);
            const g_i8: i8 = @bitCast(g_u8);
            const r_u8: u8 = @truncate(argb >> 16);
            const b_u8: u8 = @truncate(argb);

            const dr: u8 = @truncate(@as(u32, @bitCast(colorTransformDelta(g_to_r, g_i8))));
            const new_r: u8 = r_u8 +% dr;
            const new_r_i8: i8 = @bitCast(new_r);

            const db1: u8 = @truncate(@as(u32, @bitCast(colorTransformDelta(g_to_b, g_i8))));
            const db2: u8 = @truncate(@as(u32, @bitCast(colorTransformDelta(r_to_b, new_r_i8))));
            const new_b: u8 = b_u8 +% db1 +% db2;

            pixels[row_off + x] = (argb & 0xff00ff00) | (@as(u32, new_r) << 16) | @as(u32, new_b);
        }
    }
}

pub fn applySubtractGreenInverse(pixels: []u32) void {
    for (pixels) |*p| {
        const argb = p.*;
        const g: u8 = @truncate(argb >> 8);
        const r: u8 = @truncate(argb >> 16);
        const b: u8 = @truncate(argb);
        p.* = (argb & 0xff00ff00) | (@as(u32, r +% g) << 16) | @as(u32, b +% g);
    }
}

pub fn applyColorIndexingInverse(t: *const Transform, pixels: []u32) void {
    const out_w = t.xsize;
    const h = t.ysize;
    const xbits = t.bits;
    const palette = t.data;

    if (xbits == 0) {
        const total = @as(usize, out_w) * @as(usize, h);
        for (0..total) |i| {
            const idx: usize = (pixels[i] >> 8) & 0xff;
            pixels[i] = if (idx < palette.len) palette[idx] else 0;
        }
        return;
    }

    const packed_w = subsampleSize(out_w, xbits);
    const bits_per_px: u5 = @as(u5, 8) >> @intCast(xbits);
    const mask: u32 = (@as(u32, 1) << bits_per_px) - 1;
    const px_per_word: u32 = @as(u32, 1) << xbits;

    var y: usize = h;
    while (y > 0) {
        y -= 1;
        const src_row = y * packed_w;
        const dst_row = y * out_w;
        var x: usize = out_w;
        while (x > 0) {
            x -= 1;
            const packed_px = pixels[src_row + (x >> xbits)];
            const sub_idx: u5 = @intCast((@as(u32, @intCast(x)) & (px_per_word - 1)) * bits_per_px);
            const idx: usize = ((packed_px >> 8) >> sub_idx) & mask;
            pixels[dst_row + x] = if (idx < palette.len) palette[idx] else 0;
        }
    }
}

pub fn applyInverse(t: *const Transform, pixels: []u32) TransformError!void {
    switch (t.kind) {
        .predictor => try applyPredictorInverse(t, pixels),
        .color => applyColorInverse(t, pixels),
        .subtract_green => applySubtractGreenInverse(pixels),
        .color_indexing => applyColorIndexingInverse(t, pixels),
    }
}
