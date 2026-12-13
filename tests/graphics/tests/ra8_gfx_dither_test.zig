// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_gfx_dither.c`.

const std = @import("std");
const c = @import("c");

const k_dt_grad_w: u16 = 64;
const k_dt_grad_h: u16 = 32;
const k_dt_argb: usize = 4;
const k_dt_mask_dim: i32 = 64;
const k_dt_gray_max: i32 = 255;
const k_dt_step: u32 = 17;
const k_dt_seam_w: u16 = 24;
const k_dt_seam_h: u16 = 6;
const k_dt_seam_split: i32 = 10;

const k_dt_fnv_offset: u32 = 0x811C9DC5;
const k_dt_fnv_prime: u32 = 0x01000193;
const k_dt_blit_golden: u32 = 0x84769B0D;

var s_dt_fb_full: [@as(usize, k_dt_grad_w) * @as(usize, k_dt_grad_h) * k_dt_argb]u8 = @splat(0);
var s_dt_fb_tiled: [@as(usize, k_dt_seam_w) * @as(usize, k_dt_seam_h) * k_dt_argb]u8 = @splat(0);
var s_dt_fb_whole: [@as(usize, k_dt_seam_w) * @as(usize, k_dt_seam_h) * k_dt_argb]u8 = @splat(0);
var s_dt_src: [@as(usize, k_dt_grad_w) * @as(usize, k_dt_grad_h)]u8 = @splat(0);
var s_dt_pack: [(@as(usize, k_dt_grad_w) * @as(usize, k_dt_grad_h)) / 2]u8 = @splat(0);

fn fnv1a(buf: []const u8) u32 {
    var hash: u32 = k_dt_fnv_offset;
    for (buf) |b| {
        hash ^= @as(u32, b);
        hash *%= k_dt_fnv_prime;
    }
    return hash;
}

fn fillHramp(w: i32, h: i32) void {
    const wu: usize = @intCast(w);
    const hu: usize = @intCast(h);
    for (0..hu) |y| {
        for (0..wu) |x| {
            s_dt_src[(y * wu) + x] = @intCast((@as(u32, @intCast(x)) * @as(u32, @intCast(k_dt_gray_max))) / @as(u32, @intCast(w - 1)));
        }
    }
}

// MC/DC: Decision `if (src == nullptr || w <= 0 || h <= 0)` (3 conditions) + not-init guard.
test "blit-dither MC/DC not-init + src/dim guards" {
    _ = c.ra8_gfx_deinit();
    defer _ = c.ra8_gfx_deinit();

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.ra8_gfx_blit_gray8_dither(&s_dt_src, 8, 8, 0, 0));
    s_dt_fb_full = @splat(0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_init(&s_dt_fb_full, k_dt_grad_w, k_dt_grad_h, c.k_ra8_gfx_format_argb8888));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_blit_gray8_dither(&s_dt_src, 8, 8, 0, 0));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_gfx_blit_gray8_dither(null, 8, 8, 0, 0));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_gfx_blit_gray8_dither(&s_dt_src, 0, 8, 0, 0));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_gfx_blit_gray8_dither(&s_dt_src, 8, 0, 0, 0));
}

test "dither level endpoint/range/monotonic invariants" {
    var y: i32 = 0;
    while (y < k_dt_mask_dim) : (y += 1) {
        var x: i32 = 0;
        while (x < k_dt_mask_dim) : (x += 1) {
            try std.testing.expectEqual(@as(u8, 0), c.ra8_gfx_dither_gray4_level(0, x, y));
            try std.testing.expectEqual(@as(u8, c.k_ra8_gfx_dither_max_level), c.ra8_gfx_dither_gray4_level(@intCast(k_dt_gray_max), x, y));
            var prev: u8 = 0;
            var v: i32 = 0;
            while (v <= k_dt_gray_max) : (v += 1) {
                const lvl = c.ra8_gfx_dither_gray4_level(@intCast(v), x, y);
                try std.testing.expect(lvl <= c.k_ra8_gfx_dither_max_level);
                try std.testing.expect(lvl >= prev);
                prev = lvl;
            }
        }
    }
}

test "dither reproduces flat tone unbiased (no banding)" {
    const n: i32 = k_dt_mask_dim * k_dt_mask_dim;
    var v: i32 = 0;
    while (v <= k_dt_gray_max) : (v += 1) {
        var sum_gray: u32 = 0;
        var y: i32 = 0;
        while (y < k_dt_mask_dim) : (y += 1) {
            var x: i32 = 0;
            while (x < k_dt_mask_dim) : (x += 1) {
                sum_gray += @as(u32, c.ra8_gfx_dither_gray4_level(@intCast(v), x, y)) * k_dt_step;
            }
        }
        const avg: i32 = @intCast((sum_gray + @as(u32, @intCast(@divTrunc(n, 2)))) / @as(u32, @intCast(n)));
        const err: i32 = if (avg > v) (avg - v) else (v - avg);
        try std.testing.expect(err <= 1);
    }
}

test "packed gray4 == per-pixel level, correct size" {
    fillHramp(k_dt_grad_w, k_dt_grad_h);
    var size: u32 = 0;
    const err = c.ra8_gfx_dither_gray8_to_gray4(&s_dt_src, k_dt_grad_w, k_dt_grad_h, 0, 0, &s_dt_pack, s_dt_pack.len, &size);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), err);
    try std.testing.expectEqual(@as(u32, (@as(u32, k_dt_grad_w) * @as(u32, k_dt_grad_h) + 1) / 2), size);

    var y: i32 = 0;
    while (y < k_dt_grad_h) : (y += 1) {
        var x: i32 = 0;
        while (x < k_dt_grad_w) : (x += 1) {
            const i: u32 = @intCast((y * @as(i32, k_dt_grad_w)) + x);
            const expected = c.ra8_gfx_dither_gray4_level(s_dt_src[i], x, y);
            const byte = s_dt_pack[i / 2];
            const nib: u8 = if ((i & 1) == 0)
                @intCast(byte >> c.k_ra8_gfx_dither_nib_shift)
            else
                (byte & 0x0F);
            try std.testing.expectEqual(expected, nib);
        }
    }
}

test "tiled dither render == whole render (no seam)" {
    defer _ = c.ra8_gfx_deinit();
    fillHramp(k_dt_seam_w, k_dt_seam_h);
    const rw: i32 = @as(i32, k_dt_seam_w) - k_dt_seam_split;
    var left: [@as(usize, k_dt_seam_split) * @as(usize, k_dt_seam_h)]u8 = @splat(0);
    var right: [@as(usize, k_dt_seam_w - @as(u16, @intCast(k_dt_seam_split))) * @as(usize, k_dt_seam_h)]u8 = @splat(0);

    for (0..k_dt_seam_h) |y| {
        for (0..@as(usize, @intCast(k_dt_seam_split))) |x| {
            left[(y * @as(usize, @intCast(k_dt_seam_split))) + x] = s_dt_src[(y * k_dt_seam_w) + x];
        }
        for (0..@as(usize, @intCast(rw))) |x| {
            right[(y * @as(usize, @intCast(rw))) + x] = s_dt_src[(y * k_dt_seam_w) + (@as(usize, @intCast(k_dt_seam_split)) + x)];
        }
    }

    s_dt_fb_whole = @splat(0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_init(&s_dt_fb_whole, k_dt_seam_w, k_dt_seam_h, c.k_ra8_gfx_format_argb8888));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_blit_gray8_dither(&s_dt_src, k_dt_seam_w, k_dt_seam_h, 0, 0));

    s_dt_fb_tiled = @splat(0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_init(&s_dt_fb_tiled, k_dt_seam_w, k_dt_seam_h, c.k_ra8_gfx_format_argb8888));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_blit_gray8_dither(&left, k_dt_seam_split, k_dt_seam_h, 0, 0));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_blit_gray8_dither(&right, rw, k_dt_seam_h, k_dt_seam_split, 0));

    try std.testing.expectEqualSlices(u8, &s_dt_fb_whole, &s_dt_fb_tiled);
}

test "dithered ramp blit matches committed framebuffer golden" {
    defer _ = c.ra8_gfx_deinit();
    fillHramp(k_dt_grad_w, k_dt_grad_h);
    s_dt_fb_full = @splat(0);
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_init(&s_dt_fb_full, k_dt_grad_w, k_dt_grad_h, c.k_ra8_gfx_format_argb8888));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_blit_gray8_dither(&s_dt_src, k_dt_grad_w, k_dt_grad_h, 0, 0));
    try std.testing.expectEqual(k_dt_blit_golden, fnv1a(&s_dt_fb_full));
}

// MC/DC: Decision `if (w <= 0 || h <= 0)` (2 conditions).
test "packed-dither MC/DC dimension + pointer + capacity guards" {
    var size: u32 = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_gfx_dither_gray8_to_gray4(null, 4, 4, 0, 0, &s_dt_pack, s_dt_pack.len, &size));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_gfx_dither_gray8_to_gray4(&s_dt_src, 4, 4, 0, 0, null, s_dt_pack.len, &size));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.ra8_gfx_dither_gray8_to_gray4(&s_dt_src, 4, 4, 0, 0, &s_dt_pack, s_dt_pack.len, null));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_dither_gray8_to_gray4(&s_dt_src, k_dt_grad_w, k_dt_grad_h, 0, 0, &s_dt_pack, s_dt_pack.len, &size));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_gfx_dither_gray8_to_gray4(&s_dt_src, 0, k_dt_grad_h, 0, 0, &s_dt_pack, s_dt_pack.len, &size));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.ra8_gfx_dither_gray8_to_gray4(&s_dt_src, k_dt_grad_w, 0, 0, 0, &s_dt_pack, s_dt_pack.len, &size));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_no_mem), c.ra8_gfx_dither_gray8_to_gray4(&s_dt_src, 4, 4, 0, 0, &s_dt_pack, 7, &size));
}
