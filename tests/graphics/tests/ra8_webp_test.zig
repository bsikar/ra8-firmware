// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_webp.c`.

const std = @import("std");
const c = @import("c");

const k_t_scratch_log2: u5 = 20;
const k_t_tiny_cap: usize = 64;

const s_webp_lossless = [_]u8{
    0x52, 0x49, 0x46, 0x46, 0x2C, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50, 0x56,
    0x50, 0x38, 0x4C, 0x1F, 0x00, 0x00, 0x00, 0x2F, 0x07, 0xC0, 0x01, 0x00, 0xCD,
    0x65, 0x44, 0xFF, 0x63, 0x17, 0x85, 0x28, 0x78, 0xFF, 0x03, 0x42, 0x02, 0xC2,
    0x14, 0xFF, 0x77, 0x6A, 0x0E, 0x0C, 0x48, 0xC4, 0x04, 0x80, 0xAD, 0x0D, 0x00,
};

const s_webp_lossy = [_]u8{
    0x52, 0x49, 0x46, 0x46, 0x4C, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50, 0x56, 0x50,
    0x38, 0x20, 0x40, 0x00, 0x00, 0x00, 0xD0, 0x01, 0x00, 0x9D, 0x01, 0x2A, 0x08, 0x00,
    0x08, 0x00, 0x01, 0x40, 0x26, 0x25, 0xA8, 0x02, 0x74, 0x01, 0x0F, 0x0C, 0x06, 0xC5,
    0xE0, 0x00, 0xFE, 0xFC, 0xD2, 0xFE, 0x92, 0x7B, 0xB2, 0xF7, 0x72, 0xC7, 0x79, 0xA0,
    0xF3, 0x66, 0x26, 0x95, 0xF3, 0x4F, 0xFF, 0xF5, 0x1F, 0xCD, 0x05, 0xC9, 0x25, 0xFE,
    0xFF, 0x9F, 0xB4, 0x46, 0x43, 0xFF, 0x80, 0xFF, 0xA2, 0x97, 0x0C, 0x00, 0x00, 0x00,
};

const s_webp_wide = [_]u8{
    0x52, 0x49, 0x46, 0x46, 0x18, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50, 0x56, 0x50, 0x38, 0x4C,
    0x0C, 0x00, 0x00, 0x00, 0x2F, 0x07, 0x60, 0x00, 0x00, 0x28, 0x45, 0x15, 0xEA, 0xD1, 0xFF, 0x00,
};

const s_webp_tall = [_]u8{
    0x52, 0x49, 0x46, 0x46, 0x18, 0x00, 0x00, 0x00, 0x57, 0x45, 0x42, 0x50, 0x56, 0x50, 0x38, 0x4C,
    0x0C, 0x00, 0x00, 0x00, 0x2F, 0x01, 0xC0, 0x01, 0x08, 0x28, 0x45, 0x15, 0xEA, 0xD1, 0xFF, 0x00,
};

const k_dim: u32 = 8;
const k_bpp: u32 = 4;
const k_stride: usize = k_dim * k_bpp;
const k_fb_bytes: usize = k_dim * k_stride;
const k_alpha_opq: u8 = 255;

var s_scratch: [1 << k_t_scratch_log2]u8 align(16) = @splat(0);

fn internalFreshArena() c.ra8_webp_arena_t {
    return .{
        .base = &s_scratch,
        .cap = s_scratch.len,
        .offset = 0,
        .live = 0,
    };
}

test "ra8_webp_decode_rgba: lossless golden + arena drain" {
    var arena = internalFreshArena();
    var fb: [k_fb_bytes]u8 = @splat(0);
    var w: u32 = 0;
    var h: u32 = 0;

    const e = c.ra8_webp_decode_rgba(
        &s_webp_lossless,
        s_webp_lossless.len,
        &arena,
        &fb,
        k_stride,
        fb.len,
        &w,
        &h,
    );
    try std.testing.expectEqual(c.k_ra8_ok, e);
    try std.testing.expectEqual(k_dim, w);
    try std.testing.expectEqual(k_dim, h);

    for (0..k_dim) |y| {
        for (0..k_dim) |x| {
            const p = fb[y * k_stride + x * k_bpp ..][0..k_bpp];
            const er: u8 = @intCast((x * 32) & 0xFF);
            const eg: u8 = @intCast((y * 32) & 0xFF);
            const eb: u8 = @intCast(((x + y) * 16) & 0xFF);
            try std.testing.expectEqual(er, p[0]);
            try std.testing.expectEqual(eg, p[1]);
            try std.testing.expectEqual(eb, p[2]);
            try std.testing.expectEqual(k_alpha_opq, p[3]);
        }
    }

    try std.testing.expectEqual(@as(usize, 0), arena.live);
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
}

test "ra8_webp_decode_rgba: lossy path runs" {
    var arena = internalFreshArena();
    var fb: [k_fb_bytes]u8 = @splat(0);
    var w: u32 = 0;
    var h: u32 = 0;

    const e = c.ra8_webp_decode_rgba(
        &s_webp_lossy,
        s_webp_lossy.len,
        &arena,
        &fb,
        k_stride,
        fb.len,
        &w,
        &h,
    );
    try std.testing.expectEqual(c.k_ra8_ok, e);
    try std.testing.expectEqual(k_dim, w);
    try std.testing.expectEqual(k_dim, h);
    try std.testing.expectEqual(@as(usize, 0), arena.live);
}

test "ra8_webp_get_info: ok + null/empty guards" {
    var w: u32 = 0;
    var h: u32 = 0;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_webp_get_info(&s_webp_lossless, s_webp_lossless.len, &w, &h));
    try std.testing.expectEqual(k_dim, w);
    try std.testing.expectEqual(k_dim, h);

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_webp_get_info(null, 4, &w, &h));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_webp_get_info(&s_webp_lossless, s_webp_lossless.len, null, &h));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_webp_get_info(&s_webp_lossless, s_webp_lossless.len, &w, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_webp_get_info(&s_webp_lossless, 0, &w, &h));
}

test "ra8_webp_get_info: garbage rejected" {
    const garbage = [_]u8{ 0xDE, 0xAD, 0xBE, 0xEF, 0x00, 0x11, 0x22, 0x33 };
    var w: u32 = 0;
    var h: u32 = 0;
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        c.ra8_webp_get_info(&garbage, garbage.len, &w, &h),
    );
}

test "ra8_webp_get_info: dimension cap MC/DC" {
    var w: u32 = 0;
    var h: u32 = 0;

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_webp_get_info(&s_webp_lossless, s_webp_lossless.len, &w, &h));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_webp_get_info(&s_webp_wide, s_webp_wide.len, &w, &h));
    try std.testing.expectEqual(c.k_ra8_err_not_supported, c.ra8_webp_get_info(&s_webp_tall, s_webp_tall.len, &w, &h));
}

test "ra8_webp_decode_rgba: null guards" {
    var arena = internalFreshArena();
    var fb: [k_fb_bytes]u8 = @splat(0);

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_webp_decode_rgba(null, 4, &arena, &fb, k_stride, fb.len, null, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_webp_decode_rgba(&s_webp_lossless, s_webp_lossless.len, null, &fb, k_stride, fb.len, null, null),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_webp_decode_rgba(&s_webp_lossless, s_webp_lossless.len, &arena, null, k_stride, fb.len, null, null),
    );
}

test "ra8_webp_decode_rgba: header error propagates" {
    var arena = internalFreshArena();
    var fb: [k_fb_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_webp_decode_rgba(&s_webp_wide, s_webp_wide.len, &arena, &fb, k_stride, fb.len, null, null),
    );
}

test "ra8_webp_decode_rgba: output-size MC/DC" {
    var fb: [k_fb_bytes]u8 = @splat(0);

    var a1 = internalFreshArena();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_webp_decode_rgba(&s_webp_lossless, s_webp_lossless.len, &a1, &fb, k_stride, fb.len, null, null),
    );

    var a2 = internalFreshArena();
    try std.testing.expectEqual(
        c.k_ra8_err_range_check_failed,
        c.ra8_webp_decode_rgba(&s_webp_lossless, s_webp_lossless.len, &a2, &fb, k_bpp * 4, fb.len, null, null),
    );

    var a3 = internalFreshArena();
    try std.testing.expectEqual(
        c.k_ra8_err_range_check_failed,
        c.ra8_webp_decode_rgba(&s_webp_lossless, s_webp_lossless.len, &a3, &fb, k_stride, 100, null, null),
    );
}

test "ra8_webp_decode_rgba: stride > INT_MAX rejected" {
    var arena = internalFreshArena();
    var fb: [k_fb_bytes]u8 = @splat(0);
    const huge_stride: usize = @as(usize, @intCast(c.INT_MAX)) + 1;
    const huge_cap: usize = @as(usize, 1) << 40;
    try std.testing.expectEqual(
        c.k_ra8_err_range_check_failed,
        c.ra8_webp_decode_rgba(&s_webp_lossless, s_webp_lossless.len, &arena, &fb, huge_stride, huge_cap, null, null),
    );
}

test "ra8_webp_decode_rgba: arena OOM -> clean failure" {
    var s_tiny: [k_t_tiny_cap]u8 = @splat(0);
    var arena: c.ra8_webp_arena_t = .{ .base = &s_tiny, .cap = s_tiny.len, .offset = 0, .live = 0 };
    var fb: [k_fb_bytes]u8 = @splat(0);
    try std.testing.expectEqual(
        c.k_ra8_err_validation_failed,
        c.ra8_webp_decode_rgba(&s_webp_lossless, s_webp_lossless.len, &arena, &fb, k_stride, fb.len, null, null),
    );
    try std.testing.expectEqual(@as(usize, 0), arena.live);
}

test "ra8_webp_arena: malloc guards + bind/unbind" {
    c.ra8_webp_arena_unbind();
    try std.testing.expect(c.ra8_webp_arena_malloc(16) == null);
    try std.testing.expect(c.ra8_webp_arena_calloc(4, 4) == null);

    c.ra8_webp_arena_bind(null);
    try std.testing.expect(c.ra8_webp_arena_malloc(16) == null);

    var s_buffer: [32]u8 = @splat(0);
    var a: c.ra8_webp_arena_t = .{ .base = &s_buffer, .cap = s_buffer.len, .offset = 0, .live = 0 };
    c.ra8_webp_arena_bind(&a);
    defer c.ra8_webp_arena_unbind();

    try std.testing.expect(c.ra8_webp_arena_malloc(33) == null);

    const p1 = c.ra8_webp_arena_malloc(16);
    try std.testing.expect(p1 != null);
    try std.testing.expectEqual(@as(usize, 16), a.offset);

    const p2 = c.ra8_webp_arena_malloc(16);
    try std.testing.expect(p2 != null);
    try std.testing.expectEqual(@as(usize, 2), a.live);
    try std.testing.expect(c.ra8_webp_arena_malloc(16) == null);

    c.ra8_webp_arena_free(p1);
    try std.testing.expectEqual(@as(usize, 1), a.live);
    try std.testing.expectEqual(@as(usize, 32), a.offset);

    c.ra8_webp_arena_free(p2);
    try std.testing.expectEqual(@as(usize, 0), a.live);
    try std.testing.expectEqual(@as(usize, 0), a.offset);

    c.ra8_webp_arena_free(p2);
    try std.testing.expectEqual(@as(usize, 0), a.live);
}

test "ra8_webp_arena_calloc: overflow MC/DC" {
    var s_buffer: [k_t_tiny_cap]u8 = @splat(0);
    var a: c.ra8_webp_arena_t = .{ .base = &s_buffer, .cap = s_buffer.len, .offset = 0, .live = 0 };
    c.ra8_webp_arena_bind(&a);
    defer c.ra8_webp_arena_unbind();

    try std.testing.expect(c.ra8_webp_arena_calloc(c.SIZE_MAX, 2) == null);

    const z_raw = c.ra8_webp_arena_calloc(4, 4);
    try std.testing.expect(z_raw != null);
    const z: [*]const u8 = @ptrCast(z_raw.?);
    for (0..16) |i| {
        try std.testing.expectEqual(@as(u8, 0), z[i]);
    }

    const before = a.offset;
    try std.testing.expect(c.ra8_webp_arena_calloc(8, 0) == null);
    try std.testing.expectEqual(before, a.offset);
}

test "ra8_webp_arena_free: null-guard MC/DC" {
    var s_buffer: [k_t_tiny_cap]u8 = @splat(0);
    var a: c.ra8_webp_arena_t = .{ .base = &s_buffer, .cap = s_buffer.len, .offset = 0, .live = 0 };
    c.ra8_webp_arena_bind(&a);

    const p = c.ra8_webp_arena_malloc(16);
    try std.testing.expect(p != null);
    try std.testing.expectEqual(@as(usize, 1), a.live);

    c.ra8_webp_arena_free(p);
    try std.testing.expectEqual(@as(usize, 0), a.live);
    try std.testing.expectEqual(@as(usize, 0), a.offset);

    const q = c.ra8_webp_arena_malloc(16);
    try std.testing.expect(q != null);
    try std.testing.expectEqual(@as(usize, 1), a.live);
    c.ra8_webp_arena_free(null);
    try std.testing.expectEqual(@as(usize, 1), a.live);

    c.ra8_webp_arena_unbind();
    c.ra8_webp_arena_free(q);
    try std.testing.expectEqual(@as(usize, 1), a.live);
}
