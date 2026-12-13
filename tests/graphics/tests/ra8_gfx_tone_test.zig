// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_gfx_tone.c`.

const std = @import("std");
const c = @import("c");

const k_tt_domain: usize = 256;
const k_tt_max_level: usize = 15;
const k_tt_step: u8 = 17;
const k_tt_tile_w: u16 = 16;
const k_tt_tile_h: u16 = 8;
const k_tt_fb_w: u16 = 32;
const k_tt_fb_h: u16 = 8;
const k_tt_argb: usize = 4;
const k_tt_flat_edge: usize = 64;

var s_tt_nominal: c.ra8_gfx_tone_map_t = .{};
var s_tt_uneven: c.ra8_gfx_tone_map_t = .{};
var s_tt_src: [k_tt_flat_edge * k_tt_flat_edge]u8 = @splat(0);
var s_tt_pack_a: [(@as(usize, k_tt_tile_w) * @as(usize, k_tt_tile_h)) / 2]u8 = @splat(0);
var s_tt_pack_b: [(@as(usize, k_tt_tile_w) * @as(usize, k_tt_tile_h)) / 2]u8 = @splat(0);
var s_tt_fb_a: [@as(usize, k_tt_fb_w) * @as(usize, k_tt_fb_h) * k_tt_argb]u8 = @splat(0);
var s_tt_fb_b: [@as(usize, k_tt_fb_w) * @as(usize, k_tt_fb_h) * k_tt_argb]u8 = @splat(0);

const k_tt_uneven = c.ra8_gfx_tone_lut_t{
    .level_gray8 = .{ 0, 6, 14, 25, 40, 58, 80, 104, 128, 152, 175, 197, 216, 232, 245, 255 },
};

fn legacyQuantise(gray8: u8, thr: u8) u8 {
    const base: u8 = gray8 / k_tt_step;
    const rem: u8 = gray8 - (base * k_tt_step);
    var out: u8 = base;
    if ((@as(u32, thr) * @as(u32, k_tt_step)) < (@as(u32, rem) * 256)) {
        out += 1;
    }
    return out;
}

test "tone curve contract" {
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_tone_lut_validate(&c.k_ra8_gfx_tone_lut_nominal));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_tone_lut_validate(&k_tt_uneven));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_gfx_tone_lut_validate(null));

    var bad = c.k_ra8_gfx_tone_lut_nominal;
    bad.level_gray8[0] = 1;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_range_check_failed), c.ra8_gfx_tone_lut_validate(&bad));

    bad = c.k_ra8_gfx_tone_lut_nominal;
    bad.level_gray8[k_tt_max_level] = 254;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_range_check_failed), c.ra8_gfx_tone_lut_validate(&bad));

    bad = c.k_ra8_gfx_tone_lut_nominal;
    bad.level_gray8[5] = bad.level_gray8[4];
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_range_check_failed), c.ra8_gfx_tone_lut_validate(&bad));

    bad = c.k_ra8_gfx_tone_lut_nominal;
    bad.level_gray8[9] = bad.level_gray8[8] - 1;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_range_check_failed), c.ra8_gfx_tone_lut_validate(&bad));
}

test "tone prepare guards" {
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_gfx_tone_prepare(&c.k_ra8_gfx_tone_lut_nominal, null));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_gfx_tone_prepare(null, &s_tt_nominal));

    var scratch: c.ra8_gfx_tone_map_t = undefined;
    @memset(std.mem.asBytes(&scratch), 0xA5);
    var bad = c.k_ra8_gfx_tone_lut_nominal;
    bad.level_gray8[3] = bad.level_gray8[2];
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_range_check_failed), c.ra8_gfx_tone_prepare(&bad, &scratch));
    try std.testing.expectEqual(@as(u8, 0xA5), scratch.level[0]);
    try std.testing.expectEqual(@as(u8, 0xA5), scratch.level[k_tt_domain - 1]);
}

test "prepared map invariants" {
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_tone_prepare(&c.k_ra8_gfx_tone_lut_nominal, &s_tt_nominal));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_tone_prepare(&k_tt_uneven, &s_tt_uneven));

    const maps = [_]*const c.ra8_gfx_tone_map_t{ &s_tt_nominal, &s_tt_uneven };
    const luts = [_]*const c.ra8_gfx_tone_lut_t{ &c.k_ra8_gfx_tone_lut_nominal, &k_tt_uneven };
    for (0..2) |m| {
        const map = maps[m];
        const lut = luts[m];
        try std.testing.expectEqual(@as(u8, 0), map.level[0]);
        try std.testing.expectEqual(@as(u8, k_tt_max_level), map.level[k_tt_domain - 1]);
        try std.testing.expectEqual(@as(u16, 0), map.up_threshold[k_tt_domain - 1]);
        for (0..k_tt_domain) |v| {
            const n = map.level[v];
            try std.testing.expect(n <= k_tt_max_level);
            try std.testing.expect(map.up_threshold[v] <= 256);
            try std.testing.expect(@as(usize, lut.level_gray8[n]) <= v);
            if (n < k_tt_max_level) {
                try std.testing.expect(v < @as(usize, lut.level_gray8[n + 1]));
            }
            if (v > 0) {
                try std.testing.expect(map.level[v - 1] <= n);
            }
            try std.testing.expect(c.ra8_gfx_tone_quantise(map, @intCast(v), 0) <= k_tt_max_level);
        }
    }
}

test "nominal curve == closed-form rule" {
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_tone_prepare(&c.k_ra8_gfx_tone_lut_nominal, &s_tt_nominal));
    for (0..k_tt_domain) |v| {
        for (0..k_tt_domain) |t| {
            try std.testing.expectEqual(
                legacyQuantise(@intCast(v), @intCast(t)),
                c.ra8_gfx_tone_quantise(&s_tt_nominal, @intCast(v), @intCast(t)),
            );
        }
    }
}

test "NULL tone map == nominal dither" {
    defer _ = c.ra8_gfx_deinit();

    for (0..k_tt_domain) |v| {
        try std.testing.expectEqual(
            c.ra8_gfx_dither_gray4_level(@intCast(v), 3, 5),
            c.ra8_gfx_dither_gray4_level_tone(null, @intCast(v), 3, 5),
        );
    }

    for (0..(@as(usize, k_tt_tile_w) * @as(usize, k_tt_tile_h))) |i| {
        s_tt_src[i] = @truncate(i * 3);
    }
    var size_a: u32 = 0;
    var size_b: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_dither_gray8_to_gray4(&s_tt_src, k_tt_tile_w, k_tt_tile_h, 7, 9, &s_tt_pack_a, s_tt_pack_a.len, &size_a));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_dither_gray8_to_gray4_tone(null, &s_tt_src, k_tt_tile_w, k_tt_tile_h, 7, 9, &s_tt_pack_b, s_tt_pack_b.len, &size_b));
    try std.testing.expectEqual(size_a, size_b);
    try std.testing.expectEqualSlices(u8, s_tt_pack_a[0..size_a], s_tt_pack_b[0..size_a]);

    for (0..(@as(usize, k_tt_fb_w) * @as(usize, k_tt_fb_h))) |i| {
        s_tt_src[i] = @truncate(i * 7);
    }
    s_tt_fb_a = @splat(0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_init(&s_tt_fb_a, k_tt_fb_w, k_tt_fb_h, c.k_ra8_gfx_format_argb8888));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_blit_gray8_dither(&s_tt_src, k_tt_fb_w, k_tt_fb_h, 0, 0));

    s_tt_fb_b = @splat(0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_init(&s_tt_fb_b, k_tt_fb_w, k_tt_fb_h, c.k_ra8_gfx_format_argb8888));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_blit_gray8_dither_tone(null, &s_tt_src, k_tt_fb_w, k_tt_fb_h, 0, 0));
    try std.testing.expectEqualSlices(u8, &s_tt_fb_a, &s_tt_fb_b);
}

test "uneven curve remaps tone, unbiased" {
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_tone_prepare(&k_tt_uneven, &s_tt_uneven));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_tone_prepare(&c.k_ra8_gfx_tone_lut_nominal, &s_tt_nominal));

    var differences: u32 = 0;
    for (0..k_tt_domain) |v| {
        if (s_tt_uneven.level[v] != s_tt_nominal.level[v]) {
            differences += 1;
        }
    }
    try std.testing.expect(differences > 0);
    try std.testing.expectEqual(@as(u8, 4), c.ra8_gfx_tone_quantise(&s_tt_uneven, 40, 0));
    try std.testing.expectEqual(@as(u8, 4), c.ra8_gfx_tone_quantise(&s_tt_uneven, 40, 255));

    const flat: u32 = 100;
    var total: u32 = 0;
    var y: i32 = 0;
    while (y < @as(i32, @intCast(k_tt_flat_edge))) : (y += 1) {
        var x: i32 = 0;
        while (x < @as(i32, @intCast(k_tt_flat_edge))) : (x += 1) {
            const level = c.ra8_gfx_dither_gray4_level_tone(&s_tt_uneven, @intCast(flat), x, y);
            try std.testing.expect(level <= k_tt_max_level);
            total += @as(u32, k_tt_uneven.level_gray8[level]);
        }
    }
    const mean: u32 = total / (@as(u32, @intCast(k_tt_flat_edge)) * @as(u32, @intCast(k_tt_flat_edge)));
    try std.testing.expect(mean >= flat - 3);
    try std.testing.expect(mean <= flat + 3);
}
