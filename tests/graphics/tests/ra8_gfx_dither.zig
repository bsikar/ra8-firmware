// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_gfx_dither`.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_gfx = @import("fw_gfx");
const fw_err = fw_core.err;
const gfx = fw_gfx.abi;
const gfx_format_argb8888: u8 = @backingInt(fw_gfx.PixelFormat.argb8888);

const dt_grad_w: u16 = 64;
const dt_grad_h: u16 = 32;
const dt_argb: usize = 4;
const dt_mask_dim: i32 = 64;
const dt_gray_max: i32 = 255;
const dt_step: u32 = 17;
const dt_seam_w: u16 = 24;
const dt_seam_h: u16 = 6;
const dt_seam_split: i32 = 10;

const dt_fnv_offset: u32 = 0x811C9DC5;
const dt_fnv_prime: u32 = 0x01000193;
const dt_blit_golden: u32 = 0x84769B0D;

var dt_fb_full: [@as(usize, dt_grad_w) * @as(usize, dt_grad_h) * dt_argb]u8 = @splat(0);
var dt_fb_tiled: [@as(usize, dt_seam_w) * @as(usize, dt_seam_h) * dt_argb]u8 = @splat(0);
var dt_fb_whole: [@as(usize, dt_seam_w) * @as(usize, dt_seam_h) * dt_argb]u8 = @splat(0);
var dt_src: [@as(usize, dt_grad_w) * @as(usize, dt_grad_h)]u8 = @splat(0);
var dt_pack: [(@as(usize, dt_grad_w) * @as(usize, dt_grad_h)) / 2]u8 = @splat(0);

fn fnv1a(buf: []const u8) u32 {
    var hash: u32 = dt_fnv_offset;
    for (buf) |b| {
        hash ^= @as(u32, b);
        hash *%= dt_fnv_prime;
    }
    return hash;
}

fn fillHramp(w: i32, h: i32) void {
    const wu: usize = @intCast(w);
    const hu: usize = @intCast(h);
    for (0..hu) |y| {
        for (0..wu) |x| {
            dt_src[(y * wu) + x] = @intCast((@as(u32, @intCast(x)) * @as(u32, @intCast(dt_gray_max))) / @as(u32, @intCast(w - 1)));
        }
    }
}

// MC/DC: Decision `if (src == nullptr || w <= 0 || h <= 0)` (3 conditions) + not-init guard.
test "blit-dither MC/DC not-init + src/dim guards" {
    _ = gfx.fw_gfx_deinit();
    defer _ = gfx.fw_gfx_deinit();

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.not_initialized), gfx.fw_gfx_blit_gray8_dither(&dt_src, 8, 8, 0, 0));
    dt_fb_full = @splat(0);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_init(&dt_fb_full, dt_grad_w, dt_grad_h, gfx_format_argb8888));

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_blit_gray8_dither(&dt_src, 8, 8, 0, 0));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), gfx.fw_gfx_blit_gray8_dither(null, 8, 8, 0, 0));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), gfx.fw_gfx_blit_gray8_dither(&dt_src, 0, 8, 0, 0));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), gfx.fw_gfx_blit_gray8_dither(&dt_src, 8, 0, 0, 0));
}

test "dither level endpoint/range/monotonic invariants" {
    var y: i32 = 0;
    while (y < dt_mask_dim) : (y += 1) {
        var x: i32 = 0;
        while (x < dt_mask_dim) : (x += 1) {
            try std.testing.expectEqual(@as(u8, 0), gfx.fw_gfx_dither_gray4_level(0, x, y));
            try std.testing.expectEqual(@as(u8, fw_gfx.dither.dither.max_level), gfx.fw_gfx_dither_gray4_level(@intCast(dt_gray_max), x, y));
            var prev: u8 = 0;
            var v: i32 = 0;
            while (v <= dt_gray_max) : (v += 1) {
                const lvl = gfx.fw_gfx_dither_gray4_level(@intCast(v), x, y);
                try std.testing.expect(lvl <= fw_gfx.dither.dither.max_level);
                try std.testing.expect(lvl >= prev);
                prev = lvl;
            }
        }
    }
}

test "dither reproduces flat tone unbiased (no banding)" {
    const n: i32 = dt_mask_dim * dt_mask_dim;
    var v: i32 = 0;
    while (v <= dt_gray_max) : (v += 1) {
        var sum_gray: u32 = 0;
        var y: i32 = 0;
        while (y < dt_mask_dim) : (y += 1) {
            var x: i32 = 0;
            while (x < dt_mask_dim) : (x += 1) {
                sum_gray += @as(u32, gfx.fw_gfx_dither_gray4_level(@intCast(v), x, y)) * dt_step;
            }
        }
        const avg: i32 = @intCast((sum_gray + @as(u32, @intCast(@divTrunc(n, 2)))) / @as(u32, @intCast(n)));
        const err: i32 = if (avg > v) (avg - v) else (v - avg);
        try std.testing.expect(err <= 1);
    }
}

test "packed gray4 == per-pixel level, correct size" {
    fillHramp(dt_grad_w, dt_grad_h);
    var size: u32 = 0;
    const err = gfx.fw_gfx_dither_gray8_to_gray4(&dt_src, dt_grad_w, dt_grad_h, 0, 0, &dt_pack, dt_pack.len, &size);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), err);
    try std.testing.expectEqual(@as(u32, (@as(u32, dt_grad_w) * @as(u32, dt_grad_h) + 1) / 2), size);

    var y: i32 = 0;
    while (y < dt_grad_h) : (y += 1) {
        var x: i32 = 0;
        while (x < dt_grad_w) : (x += 1) {
            const i: u32 = @intCast((y * @as(i32, dt_grad_w)) + x);
            const expected = gfx.fw_gfx_dither_gray4_level(dt_src[i], x, y);
            const byte = dt_pack[i / 2];
            const nib: u8 = if ((i & 1) == 0)
                @intCast(byte >> fw_gfx.dither.dither.nib_shift)
            else
                (byte & 0x0F);
            try std.testing.expectEqual(expected, nib);
        }
    }
}

test "tiled dither render == whole render (no seam)" {
    defer _ = gfx.fw_gfx_deinit();
    fillHramp(dt_seam_w, dt_seam_h);
    const rw: i32 = @as(i32, dt_seam_w) - dt_seam_split;
    var left: [@as(usize, dt_seam_split) * @as(usize, dt_seam_h)]u8 = @splat(0);
    var right: [@as(usize, dt_seam_w - @as(u16, @intCast(dt_seam_split))) * @as(usize, dt_seam_h)]u8 = @splat(0);

    for (0..dt_seam_h) |y| {
        for (0..@as(usize, @intCast(dt_seam_split))) |x| {
            left[(y * @as(usize, @intCast(dt_seam_split))) + x] = dt_src[(y * dt_seam_w) + x];
        }
        for (0..@as(usize, @intCast(rw))) |x| {
            right[(y * @as(usize, @intCast(rw))) + x] = dt_src[(y * dt_seam_w) + (@as(usize, @intCast(dt_seam_split)) + x)];
        }
    }

    dt_fb_whole = @splat(0);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_init(&dt_fb_whole, dt_seam_w, dt_seam_h, gfx_format_argb8888));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_blit_gray8_dither(&dt_src, dt_seam_w, dt_seam_h, 0, 0));

    dt_fb_tiled = @splat(0);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_init(&dt_fb_tiled, dt_seam_w, dt_seam_h, gfx_format_argb8888));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_blit_gray8_dither(&left, dt_seam_split, dt_seam_h, 0, 0));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_blit_gray8_dither(&right, rw, dt_seam_h, dt_seam_split, 0));

    try std.testing.expectEqualSlices(u8, &dt_fb_whole, &dt_fb_tiled);
}

test "dithered ramp blit matches committed framebuffer golden" {
    defer _ = gfx.fw_gfx_deinit();
    fillHramp(dt_grad_w, dt_grad_h);
    dt_fb_full = @splat(0);
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_init(&dt_fb_full, dt_grad_w, dt_grad_h, gfx_format_argb8888));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_blit_gray8_dither(&dt_src, dt_grad_w, dt_grad_h, 0, 0));
    try std.testing.expectEqual(dt_blit_golden, fnv1a(&dt_fb_full));
}

// MC/DC: Decision `if (w <= 0 || h <= 0)` (2 conditions).
test "packed-dither MC/DC dimension + pointer + capacity guards" {
    var size: u32 = 0;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), gfx.fw_gfx_dither_gray8_to_gray4(null, 4, 4, 0, 0, &dt_pack, dt_pack.len, &size));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), gfx.fw_gfx_dither_gray8_to_gray4(&dt_src, 4, 4, 0, 0, null, dt_pack.len, &size));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), gfx.fw_gfx_dither_gray8_to_gray4(&dt_src, 4, 4, 0, 0, &dt_pack, dt_pack.len, null));

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), gfx.fw_gfx_dither_gray8_to_gray4(&dt_src, dt_grad_w, dt_grad_h, 0, 0, &dt_pack, dt_pack.len, &size));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), gfx.fw_gfx_dither_gray8_to_gray4(&dt_src, 0, dt_grad_h, 0, 0, &dt_pack, dt_pack.len, &size));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), gfx.fw_gfx_dither_gray8_to_gray4(&dt_src, dt_grad_w, 0, 0, 0, &dt_pack, dt_pack.len, &size));

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.no_mem), gfx.fw_gfx_dither_gray8_to_gray4(&dt_src, 4, 4, 0, 0, &dt_pack, 7, &size));
}
