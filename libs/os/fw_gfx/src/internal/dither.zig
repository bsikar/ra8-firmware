//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Blue-noise ordered dither for the e-ink panel: the toroidal mask
//! lookup, the quantise rules (flat and per-panel tone curve alike), the gray4
//! nibble packer and the level-to-color expansion. Pure integer arithmetic
//! over caller memory, so a tile quantises identically on host, emulator and
//! silicon.

const std = @import("std");
const tone_impl = @import("tone.zig");

/// The library core, re-exported so a consumer of this module reaches the
/// same error codes without importing the file twice.
pub const core = @import("root.zig");

/// The tone curve, re-exported for the same reason.
pub const tone = tone_impl;

/// The committed blue-noise threshold texture.
pub const mask = @import("dither_mask.zig").mask;

/// `fw_gfx_dither_const` and `fw_gfx_dither_scale`.
pub const dither = struct {
    pub const levels: u8 = 16;
    pub const step: u8 = 17;
    pub const max_level: u8 = 15;
    pub const nib_shift: u3 = 4;
    pub const ppb: u8 = 2;
    pub const mask_dim: u32 = 64;
    pub const mask_index_mask: u32 = 63;
    pub const rgb_g_shift: u5 = 8;
    pub const rgb_r_shift: u5 = 16;
    pub const byte_levels: u16 = 256;
    pub const mask_len: u16 = 4096;
};

comptime {
    std.debug.assert(mask.len == dither.mask_len);
    std.debug.assert(dither.mask_index_mask == dither.mask_dim - 1);
    std.debug.assert(dither.max_level == dither.levels - 1);
}

/// The toroidal mask cell for an absolute panel coordinate. The edge is a
/// power of two, so the wrap is a bitmask and abutting tiles share one phase.
fn maskIndex(x: i32, y: i32) u32 {
    const mx = @as(u32, @bitCast(x)) & dither.mask_index_mask;
    const my = @as(u32, @bitCast(y)) & dither.mask_index_mask;
    return (my * dither.mask_dim) + mx;
}

/// The threshold this pixel dithers against.
pub fn thresholdAt(x: i32, y: i32) u8 {
    return mask[maskIndex(x, y)];
}

/// The flat quantise rule: the even 17-per-level palette, rounded up when the
/// pixel's threshold falls inside the remainder. The test is the exact integer
/// form `thr * step < rem * 256`, so it never clamps and never biases.
pub inline fn quantise(gray8: u8, thr: u8) u8 {
    // Exact division by 17 for all u8 in 0..255: (gray8 * 241) >> 12 == gray8 / 17.
    const base: u8 = @intCast((@as(u32, gray8) * 241) >> 12);
    const rem = gray8 - (base * dither.step);
    const rounds_up = (@as(u32, thr) * dither.step) < (@as(u32, rem) * dither.byte_levels);
    return if (rounds_up) base + 1 else base;
}

/// The same rule against a prepared per-panel curve, falling back to
/// the flat palette when the caller has no calibration data.
pub fn quantiseAny(map: ?*const tone_impl.Map, gray8: u8, thr: u8) u8 {
    const curve = map orelse return quantise(gray8, thr);
    return tone_impl.quantise(curve, gray8, thr);
}

/// A 4-bit level as the `(n << 4) | n` gray the rest of the reader uses,
/// broadcast into all three channels.
pub fn levelToColor(level: u8) u32 {
    const gray: u32 = (@as(u32, level) << dither.nib_shift) | @as(u32, level);
    return (gray << dither.rgb_r_shift) | (gray << dither.rgb_g_shift) | gray;
}

/// The packed-gray4 byte count a `w * h` tile needs: two pixels per byte, the
/// odd pixel rounding up into a byte of its own.
pub fn packedBytesChecked(w: u32, h: u32) ?u32 {
    const px = @as(u64, w) * @as(u64, h);
    const needed = (px + 1) / dither.ppb;
    return if (needed <= std.math.maxInt(u32)) @intCast(needed) else null;
}

pub fn packedBytes(w: u32, h: u32) u32 {
    return packedBytesChecked(w, h) orelse std.math.maxInt(u32);
}

/// Quantise a gray8 tile into packed gray4, high nibble first. `origin` is the
/// tile's absolute panel position, which is what keeps the mask phase
/// continuous across tiles.
fn packTileImpl(
    comptime has_map: bool,
    map: ?*const tone_impl.Map,
    src: []const u8,
    w: usize,
    h: usize,
    origin_x: u32,
    origin_y: u32,
    out: []u8,
) void {
    const mask_mask = dither.mask_index_mask;
    var row: usize = 0;
    while (row < h) : (row += 1) {
        const my = (origin_y +% @as(u32, @intCast(row))) & mask_mask;
        const mask_row = mask[my * dither.mask_dim ..][0..dither.mask_dim];
        const row_base = row * w;
        var col: usize = 0;

        if (((row_base) & 1) == 1 and col < w) {
            const thr = mask_row[(origin_x +% @as(u32, @intCast(col))) & mask_mask];
            const lvl = if (has_map) tone_impl.quantise(map.?, src[row_base], thr) else quantise(src[row_base], thr);
            out[row_base >> 1] |= lvl;
            col += 1;
        }

        while (col + 1 < w) : (col += 2) {
            const i = row_base + col;
            const mx0 = (origin_x +% @as(u32, @intCast(col))) & mask_mask;
            const mx1 = (mx0 +% 1) & mask_mask;
            const hi = if (has_map) tone_impl.quantise(map.?, src[i], mask_row[mx0]) else quantise(src[i], mask_row[mx0]);
            const lo = if (has_map) tone_impl.quantise(map.?, src[i + 1], mask_row[mx1]) else quantise(src[i + 1], mask_row[mx1]);
            out[i >> 1] = (hi << dither.nib_shift) | lo;
        }

        if (col < w) {
            const i = row_base + col;
            const thr = mask_row[(origin_x +% @as(u32, @intCast(col))) & mask_mask];
            const lvl = if (has_map) tone_impl.quantise(map.?, src[i], thr) else quantise(src[i], thr);
            out[i >> 1] = lvl << dither.nib_shift;
        }
    }
}

pub fn packTile(
    map: ?*const tone_impl.Map,
    src: []const u8,
    w: i32,
    h: i32,
    origin_x: i32,
    origin_y: i32,
    out: []u8,
) void {
    if (w <= 0 or h <= 0) return;
    const wu: usize = @intCast(w);
    const hu: usize = @intCast(h);
    const ox: u32 = @bitCast(origin_x);
    const oy: u32 = @bitCast(origin_y);
    if (map != null) {
        packTileImpl(true, map, src, wu, hu, ox, oy, out);
    } else {
        packTileImpl(false, null, src, wu, hu, ox, oy, out);
    }
}

const dither_self = @This();

test "dither constants match the C enums" {
    try std.testing.expectEqual(@as(u8, 16), dither_self.dither.levels);
    try std.testing.expectEqual(@as(u8, 17), dither_self.dither.step);
    try std.testing.expectEqual(@as(u8, 15), dither_self.dither.max_level);
    try std.testing.expectEqual(@as(u8, 2), dither_self.dither.ppb);
    try std.testing.expectEqual(@as(u32, 64), dither_self.dither.mask_dim);
    try std.testing.expectEqual(@as(u32, 63), dither_self.dither.mask_index_mask);
    try std.testing.expectEqual(@as(u16, 256), dither_self.dither.byte_levels);
    try std.testing.expectEqual(@as(u16, 4096), dither_self.dither.mask_len);
}

test "the palette step spans the full byte range" {
    try std.testing.expectEqual(
        @as(u32, 255),
        @as(u32, dither_self.dither.step) * @as(u32, dither_self.dither.max_level),
    );
}

test "mask is the committed 64x64 texture" {
    try std.testing.expectEqual(@as(usize, 4096), dither_self.mask.len);
}

test "mask is a permutation of the byte range, 16 of each value" {
    var histogram: [256]u16 = @splat(0);
    for (dither_self.mask) |value| histogram[value] += 1;
    for (histogram) |count| try std.testing.expectEqual(@as(u16, 16), count);
}

test "mask index is row-major inside the tile" {
    try std.testing.expectEqual(@as(u32, 0), dither_self.maskIndex(0, 0));
    try std.testing.expectEqual(@as(u32, 1), dither_self.maskIndex(1, 0));
    try std.testing.expectEqual(@as(u32, 64), dither_self.maskIndex(0, 1));
    try std.testing.expectEqual(@as(u32, 4095), dither_self.maskIndex(63, 63));
}

test "mask index wraps toroidally, negatives included" {
    try std.testing.expectEqual(dither_self.maskIndex(0, 0), dither_self.maskIndex(64, 64));
    try std.testing.expectEqual(dither_self.maskIndex(5, 7), dither_self.maskIndex(69, 71));
    try std.testing.expectEqual(dither_self.maskIndex(63, 63), dither_self.maskIndex(-1, -1));
    try std.testing.expectEqual(dither_self.maskIndex(62, 0), dither_self.maskIndex(-2, 128));
}

test "quantise pins the palette anchors exactly" {
    var level: u8 = 0;
    while (level <= dither_self.dither.max_level) : (level += 1) {
        const gray = level * dither_self.dither.step;
        try std.testing.expectEqual(level, dither_self.quantise(gray, 0));
        try std.testing.expectEqual(level, dither_self.quantise(gray, 255));
    }
}

test "quantise never leaves the 4-bit range" {
    var gray: u16 = 0;
    while (gray < 256) : (gray += 1) {
        var thr: u16 = 0;
        while (thr < 256) : (thr += 17) {
            const level = dither_self.quantise(@intCast(gray), @intCast(thr));
            try std.testing.expect(level <= dither_self.dither.max_level);
        }
    }
}

test "quantise rounds up exactly when the threshold falls inside the remainder" {
    // gray 8 sits 8/17 above level 0, so thresholds below 8*256/17 = 120.4 round up.
    try std.testing.expectEqual(@as(u8, 1), dither_self.quantise(8, 0));
    try std.testing.expectEqual(@as(u8, 1), dither_self.quantise(8, 120));
    try std.testing.expectEqual(@as(u8, 0), dither_self.quantise(8, 121));
    try std.testing.expectEqual(@as(u8, 0), dither_self.quantise(8, 255));
}

test "quantise is monotone in gray for a fixed threshold" {
    var thr: u16 = 0;
    while (thr < 256) : (thr += 37) {
        var previous: u8 = 0;
        var gray: u16 = 0;
        while (gray < 256) : (gray += 1) {
            const level = dither_self.quantise(@intCast(gray), @intCast(thr));
            try std.testing.expect(level >= previous);
            previous = level;
        }
    }
}

test "a null curve falls back byte-for-byte to the flat rule" {
    var gray: u16 = 0;
    while (gray < 256) : (gray += 1) {
        const thr = dither_self.thresholdAt(@intCast(gray & 63), 3);
        try std.testing.expectEqual(
            dither_self.quantise(@intCast(gray), thr),
            dither_self.quantiseAny(null, @intCast(gray), thr),
        );
    }
}

test "the nominal curve reproduces the flat rule" {
    var map: tone.Map = undefined;
    tone.prepareMap(&tone.nominal, &map);
    var gray: u16 = 0;
    while (gray < 256) : (gray += 1) {
        var thr: u16 = 0;
        while (thr < 256) : (thr += 29) {
            try std.testing.expectEqual(
                dither_self.quantise(@intCast(gray), @intCast(thr)),
                dither_self.quantiseAny(&map, @intCast(gray), @intCast(thr)),
            );
        }
    }
}

test "level expands to a gray with the nibble replicated" {
    try std.testing.expectEqual(@as(u32, 0x000000), dither_self.levelToColor(0));
    try std.testing.expectEqual(@as(u32, 0xFFFFFF), dither_self.levelToColor(15));
    try std.testing.expectEqual(@as(u32, 0x888888), dither_self.levelToColor(8));
    try std.testing.expectEqual(@as(u32, 0x111111), dither_self.levelToColor(1));
}

test "packed byte count rounds the odd pixel up" {
    try std.testing.expectEqual(@as(u32, 1), dither_self.packedBytes(1, 1));
    try std.testing.expectEqual(@as(u32, 1), dither_self.packedBytes(2, 1));
    try std.testing.expectEqual(@as(u32, 2), dither_self.packedBytes(3, 1));
    try std.testing.expectEqual(@as(u32, 8), dither_self.packedBytes(4, 4));
}

test "packTile writes the high nibble first" {
    const src = [_]u8{ 255, 0, 0, 255 };
    var out = [_]u8{ 0xAA, 0xAA };
    dither_self.packTile(null, &src, 2, 2, 0, 0, &out);
    try std.testing.expectEqual(@as(u8, 0xF0), out[0]);
    try std.testing.expectEqual(@as(u8, 0x0F), out[1]);
}

test "packTile agrees with per-pixel quantise at the tile origin" {
    var src: [64]u8 = undefined;
    for (&src, 0..) |*pixel, i| pixel.* = @intCast((i * 7) & 0xFF);
    var out: [32]u8 = undefined;
    dither_self.packTile(null, &src, 8, 8, 13, 29, &out);

    for (src, 0..) |pixel, i| {
        const x: i32 = 13 + @as(i32, @intCast(i % 8));
        const y: i32 = 29 + @as(i32, @intCast(i / 8));
        const expected = dither_self.quantise(pixel, dither_self.thresholdAt(x, y));
        const byte = out[i / 2];
        const actual = if ((i & 1) == 0) byte >> 4 else byte & 0x0F;
        try std.testing.expectEqual(expected, actual);
    }
}

test "an odd-length tile leaves the trailing low nibble clear" {
    const src = [_]u8{ 255, 255, 255 };
    var out = [_]u8{ 0, 0 };
    dither_self.packTile(null, &src, 3, 1, 0, 0, &out);
    try std.testing.expectEqual(@as(u8, 0xFF), out[0]);
    try std.testing.expectEqual(@as(u8, 0xF0), out[1]);
}

test "tile phase is continuous across abutting tiles" {
    const flat: [16]u8 = @splat(128);
    var left: [8]u8 = undefined;
    var right: [8]u8 = undefined;
    dither_self.packTile(null, flat[0..16], 4, 4, 60, 0, &left);
    dither_self.packTile(null, flat[0..16], 4, 4, 124, 0, &right);
    try std.testing.expectEqualSlices(u8, &left, &right);
}

test "division-free quantise and pair-packed packTile match reference for all gray8/thr values and odd widths" {
    for (0..256) |g| {
        const gray8: u8 = @intCast(g);
        const ref_base = gray8 / dither.step;
        const ref_rem = gray8 - (ref_base * dither.step);
        for (0..256) |t| {
            const thr: u8 = @intCast(t);
            const ref_up = (@as(u32, thr) * dither.step) < (@as(u32, ref_rem) * dither.byte_levels);
            const expected: u8 = if (ref_up) ref_base + 1 else ref_base;
            try std.testing.expectEqual(expected, quantise(gray8, thr));
        }
    }

    // Verify odd width (7x5) with negative origin wraps identically to per-pixel nibble packing.
    const w: usize = 7;
    const h: usize = 5;
    var src: [w * h]u8 = undefined;
    for (&src, 0..) |*px, idx| px.* = @truncate(idx * 37 + 11);
    var got: [(w * h + 1) / 2]u8 = @splat(0xAA);
    var expect: [(w * h + 1) / 2]u8 = @splat(0);
    packTile(null, &src, w, h, -3, -5, &got);
    for (0..h) |r| {
        for (0..w) |c| {
            const i = r * w + c;
            const lvl = quantise(src[i], thresholdAt(-3 + @as(i32, @intCast(c)), -5 + @as(i32, @intCast(r))));
            if ((i & 1) == 0) {
                expect[i >> 1] = lvl << dither.nib_shift;
            } else {
                expect[i >> 1] |= lvl;
            }
        }
    }
    try std.testing.expectEqualSlices(u8, &expect, &got);
}
