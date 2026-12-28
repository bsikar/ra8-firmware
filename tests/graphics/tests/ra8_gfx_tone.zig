// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_gfx_tone`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_gfx = @import("fw_gfx");
const fw_err = fw_core.err;
const gfx = fw_gfx.abi;
const gfx_format_argb8888: u8 = @backingInt(fw_gfx.PixelFormat.argb8888);

const tt_domain: usize = 256;
const tt_max_level: usize = 15;
const tt_step: u8 = 17;
const tt_tile_w: u16 = 16;
const tt_tile_h: u16 = 8;
const tt_fb_w: u16 = 32;
const tt_fb_h: u16 = 8;
const tt_argb: usize = 4;
const tt_flat_edge: usize = 64;

var tt_nominal: fw_gfx.ToneMap = .{ .level = @splat(0), .up_threshold = @splat(0) };
var tt_uneven: fw_gfx.ToneMap = .{ .level = @splat(0), .up_threshold = @splat(0) };
var tt_src: [tt_flat_edge * tt_flat_edge]u8 = @splat(0);
var tt_pack_a: [(@as(usize, tt_tile_w) * @as(usize, tt_tile_h)) / 2]u8 = @splat(0);
var tt_pack_b: [(@as(usize, tt_tile_w) * @as(usize, tt_tile_h)) / 2]u8 = @splat(0);
var tt_fb_a: [@as(usize, tt_fb_w) * @as(usize, tt_fb_h) * tt_argb]u8 = @splat(0);
var tt_fb_b: [@as(usize, tt_fb_w) * @as(usize, tt_fb_h) * tt_argb]u8 = @splat(0);

const tt_uneven_val = fw_gfx.ToneLut{
    .level_gray8 = .{ 0, 6, 14, 25, 40, 58, 80, 104, 128, 152, 175, 197, 216, 232, 245, 255 },
};

fn legacyQuantise(gray8: u8, thr: u8) u8 {
    const base: u8 = gray8 / tt_step;
    const rem: u8 = gray8 - (base * tt_step);
    var out: u8 = base;
    if ((@as(u32, thr) * @as(u32, tt_step)) < (@as(u32, rem) * 256)) {
        out += 1;
    }
    return out;
}

test "tone curve contract" {
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_tone_lut_validate(fw_gfx.tone_lut_nominal));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_tone_lut_validate(&tt_uneven_val));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), gfx.fw_gfx_tone_lut_validate(null));

    var bad = fw_gfx.tone_lut_nominal.*;
    bad.level_gray8[0] = 1;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.range_check_failed), gfx.fw_gfx_tone_lut_validate(&bad));

    bad = fw_gfx.tone_lut_nominal.*;
    bad.level_gray8[tt_max_level] = 254;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.range_check_failed), gfx.fw_gfx_tone_lut_validate(&bad));

    bad = fw_gfx.tone_lut_nominal.*;
    bad.level_gray8[5] = bad.level_gray8[4];
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.range_check_failed), gfx.fw_gfx_tone_lut_validate(&bad));

    bad = fw_gfx.tone_lut_nominal.*;
    bad.level_gray8[9] = bad.level_gray8[8] - 1;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.range_check_failed), gfx.fw_gfx_tone_lut_validate(&bad));
}

test "tone prepare guards" {
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), gfx.fw_gfx_tone_prepare(fw_gfx.tone_lut_nominal, null));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), gfx.fw_gfx_tone_prepare(null, &tt_nominal));

    var scratch: fw_gfx.ToneMap = undefined;
    @memset(std.mem.asBytes(&scratch), 0xA5);
    var bad = fw_gfx.tone_lut_nominal.*;
    bad.level_gray8[3] = bad.level_gray8[2];
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.range_check_failed), gfx.fw_gfx_tone_prepare(&bad, &scratch));
    try std.testing.expectEqual(@as(u8, 0xA5), scratch.level[0]);
    try std.testing.expectEqual(@as(u8, 0xA5), scratch.level[tt_domain - 1]);
}

test "prepared map invariants" {
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_tone_prepare(fw_gfx.tone_lut_nominal, &tt_nominal));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_tone_prepare(&tt_uneven_val, &tt_uneven));

    const maps = [_]*const fw_gfx.ToneMap{ &tt_nominal, &tt_uneven };
    const luts = [_]*const fw_gfx.ToneLut{ fw_gfx.tone_lut_nominal, &tt_uneven_val };
    for (0..2) |m| {
        const map = maps[m];
        const lut = luts[m];
        try std.testing.expectEqual(@as(u8, 0), map.level[0]);
        try std.testing.expectEqual(@as(u8, tt_max_level), map.level[tt_domain - 1]);
        try std.testing.expectEqual(@as(u16, 0), map.up_threshold[tt_domain - 1]);
        for (0..tt_domain) |v| {
            const n = map.level[v];
            try std.testing.expect(n <= tt_max_level);
            try std.testing.expect(map.up_threshold[v] <= 256);
            try std.testing.expect(@as(usize, lut.level_gray8[n]) <= v);
            if (n < tt_max_level) {
                try std.testing.expect(v < @as(usize, lut.level_gray8[n + 1]));
            }
            if (v > 0) {
                try std.testing.expect(map.level[v - 1] <= n);
            }
            try std.testing.expect(gfx.fw_gfx_tone_quantise(map, @intCast(v), 0) <= tt_max_level);
        }
    }
}

test "nominal curve == closed-form rule" {
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_tone_prepare(fw_gfx.tone_lut_nominal, &tt_nominal));
    for (0..tt_domain) |v| {
        for (0..tt_domain) |t| {
            try std.testing.expectEqual(
                legacyQuantise(@intCast(v), @intCast(t)),
                gfx.fw_gfx_tone_quantise(&tt_nominal, @intCast(v), @intCast(t)),
            );
        }
    }
}

test "NULL tone map == nominal dither" {
    defer _ = gfx.fw_gfx_deinit();

    for (0..tt_domain) |v| {
        try std.testing.expectEqual(
            gfx.fw_gfx_dither_gray4_level(@intCast(v), 3, 5),
            gfx.fw_gfx_dither_gray4_level_tone(null, @intCast(v), 3, 5),
        );
    }

    for (0..(@as(usize, tt_tile_w) * @as(usize, tt_tile_h))) |i| {
        tt_src[i] = @truncate(i * 3);
    }
    var size_a: u32 = 0;
    var size_b: u32 = 0;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_dither_gray8_to_gray4(&tt_src, tt_tile_w, tt_tile_h, 7, 9, &tt_pack_a, tt_pack_a.len, &size_a));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_dither_gray8_to_gray4_tone(null, &tt_src, tt_tile_w, tt_tile_h, 7, 9, &tt_pack_b, tt_pack_b.len, &size_b));
    try std.testing.expectEqual(size_a, size_b);
    try std.testing.expectEqualSlices(u8, tt_pack_a[0..size_a], tt_pack_b[0..size_a]);

    for (0..(@as(usize, tt_fb_w) * @as(usize, tt_fb_h))) |i| {
        tt_src[i] = @truncate(i * 7);
    }
    tt_fb_a = @splat(0);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_init(&tt_fb_a, tt_fb_w, tt_fb_h, gfx_format_argb8888));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_blit_gray8_dither(&tt_src, tt_fb_w, tt_fb_h, 0, 0));

    tt_fb_b = @splat(0);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_init(&tt_fb_b, tt_fb_w, tt_fb_h, gfx_format_argb8888));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_blit_gray8_dither_tone(null, &tt_src, tt_fb_w, tt_fb_h, 0, 0));
    try std.testing.expectEqualSlices(u8, &tt_fb_a, &tt_fb_b);
}

test "uneven curve remaps tone, unbiased" {
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_tone_prepare(&tt_uneven_val, &tt_uneven));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_tone_prepare(fw_gfx.tone_lut_nominal, &tt_nominal));

    var differences: u32 = 0;
    for (0..tt_domain) |v| {
        if (tt_uneven.level[v] != tt_nominal.level[v]) {
            differences += 1;
        }
    }
    try std.testing.expect(differences > 0);
    try std.testing.expectEqual(@as(u8, 4), gfx.fw_gfx_tone_quantise(&tt_uneven, 40, 0));
    try std.testing.expectEqual(@as(u8, 4), gfx.fw_gfx_tone_quantise(&tt_uneven, 40, 255));

    const flat: u32 = 100;
    var total: u32 = 0;
    var y: i32 = 0;
    while (y < @as(i32, @intCast(tt_flat_edge))) : (y += 1) {
        var x: i32 = 0;
        while (x < @as(i32, @intCast(tt_flat_edge))) : (x += 1) {
            const level = gfx.fw_gfx_dither_gray4_level_tone(&tt_uneven, @intCast(flat), x, y);
            try std.testing.expect(level <= tt_max_level);
            total += @as(u32, tt_uneven_val.level_gray8[level]);
        }
    }
    const mean: u32 = total / (@as(u32, @intCast(tt_flat_edge)) * @as(u32, @intCast(tt_flat_edge)));
    try std.testing.expect(mean >= flat - 3);
    try std.testing.expect(mean <= flat + 3);
}
