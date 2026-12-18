// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_img_arena_cov.c`.

const std = @import("std");
const c = @import("graphics_test_compat");

const k_arena_fill_stale: u8 = 0xAB;
const k_arena_stale_bytes: usize = 16;
const k_arena_bytes_large: usize = 128;
const k_arena_bytes_small: usize = 64;

// MC/DC: `if (aligned > (a->cap - a->offset))` (1 condition, ra8_img_arena.c line 64).
test "ra8_img_arena_malloc: partial-capacity OOM (line 65)" {
    var buf: [32]u8 = @splat(0);
    var arena = c.ra8_img_arena_t{
        .base = &buf,
        .cap = buf.len,
        .offset = 0,
        .live = 0,
    };
    c.ra8_img_arena_bind(&arena);
    defer c.ra8_img_arena_unbind();

    const first = c.ra8_img_arena_malloc(16);
    try std.testing.expect(first != null);
    try std.testing.expectEqual(@as(usize, 16), arena.offset);
    try std.testing.expectEqual(@as(u32, 1), arena.live);

    const second = c.ra8_img_arena_malloc(32);
    try std.testing.expect(second == null);
    try std.testing.expectEqual(@as(usize, 16), arena.offset);
    try std.testing.expectEqual(@as(u32, 1), arena.live);

    c.ra8_img_arena_free(first);
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
    try std.testing.expectEqual(@as(u32, 0), arena.live);
}

test "ra8_img_arena_realloc_sized: non-nullptr p, success + copy > 0" {
    var buf: [k_arena_bytes_large]u8 = @splat(0);
    var arena = c.ra8_img_arena_t{
        .base = &buf,
        .cap = buf.len,
        .offset = 0,
        .live = 0,
    };
    c.ra8_img_arena_bind(&arena);
    defer c.ra8_img_arena_unbind();

    const old_raw = c.ra8_img_arena_malloc(16);
    try std.testing.expect(old_raw != null);
    const old_blk: [*]u8 = @ptrCast(old_raw.?);
    @memset(old_blk[0..k_arena_stale_bytes], k_arena_fill_stale);

    const new_raw = c.ra8_img_arena_realloc_sized(old_raw, 16, 32);
    try std.testing.expect(new_raw != null);
    const new_blk: [*]const u8 = @ptrCast(new_raw.?);

    for (0..16) |i| {
        try std.testing.expectEqual(@as(u8, 0xAB), new_blk[i]);
    }

    try std.testing.expect(@intFromPtr(new_raw.?) != @intFromPtr(old_raw.?));
    try std.testing.expectEqual(@as(u32, 1), arena.live);

    c.ra8_img_arena_free(new_raw);
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
    try std.testing.expectEqual(@as(u32, 0), arena.live);
}

test "ra8_img_arena_realloc_sized: non-nullptr p, fresh-alloc fails" {
    var buf: [32]u8 = @splat(0);
    var arena = c.ra8_img_arena_t{
        .base = &buf,
        .cap = buf.len,
        .offset = 0,
        .live = 0,
    };
    c.ra8_img_arena_bind(&arena);
    defer c.ra8_img_arena_unbind();

    const p = c.ra8_img_arena_malloc(16);
    try std.testing.expect(p != null);
    try std.testing.expectEqual(@as(usize, 16), arena.offset);

    const result = c.ra8_img_arena_realloc_sized(p, 16, 32);
    try std.testing.expect(result == null);

    try std.testing.expectEqual(@as(usize, 16), arena.offset);
    try std.testing.expectEqual(@as(u32, 1), arena.live);

    c.ra8_img_arena_free(p);
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
}

test "ra8_img_arena_realloc_sized: oldsz=0 skips memcpy (line 98 false)" {
    var buf: [k_arena_bytes_small]u8 = @splat(0);
    var arena = c.ra8_img_arena_t{
        .base = &buf,
        .cap = buf.len,
        .offset = 0,
        .live = 0,
    };
    c.ra8_img_arena_bind(&arena);
    defer c.ra8_img_arena_unbind();

    const zero_blk = c.ra8_img_arena_malloc(0);
    try std.testing.expect(zero_blk != null);
    try std.testing.expectEqual(@as(usize, c.k_ra8_imgdec_scratch_align), arena.offset);
    try std.testing.expectEqual(@as(u32, 1), arena.live);

    const fresh = c.ra8_img_arena_realloc_sized(zero_blk, 0, 16);
    try std.testing.expect(fresh != null);
    try std.testing.expectEqual(@as(u32, 1), arena.live);

    c.ra8_img_arena_free(fresh);
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
    try std.testing.expectEqual(@as(u32, 0), arena.live);
}

test "ra8_img_arena_realloc_sized: shrink (oldsz > newsz -> copy = newsz)" {
    var buf: [k_arena_bytes_large]u8 = @splat(0);
    var arena = c.ra8_img_arena_t{
        .base = &buf,
        .cap = buf.len,
        .offset = 0,
        .live = 0,
    };
    c.ra8_img_arena_bind(&arena);
    defer c.ra8_img_arena_unbind();

    const old_raw = c.ra8_img_arena_malloc(32);
    try std.testing.expect(old_raw != null);
    const old_blk: [*]u8 = @ptrCast(old_raw.?);
    for (0..32) |i| {
        old_blk[i] = @intCast(i);
    }

    const new_raw = c.ra8_img_arena_realloc_sized(old_raw, 32, 16);
    try std.testing.expect(new_raw != null);
    const new_blk: [*]const u8 = @ptrCast(new_raw.?);

    for (0..16) |i| {
        try std.testing.expectEqual(@as(u8, @intCast(i)), new_blk[i]);
    }
    try std.testing.expectEqual(@as(u32, 1), arena.live);

    c.ra8_img_arena_free(new_raw);
    try std.testing.expectEqual(@as(u32, 0), arena.live);
}
