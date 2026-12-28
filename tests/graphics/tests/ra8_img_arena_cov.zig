// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Coverage tests for `fw_imgdec.scratch` bump allocation and realloc paths.

const std = @import("std");
const fw_imgdec = @import("fw_imgdec");
const scratch = fw_imgdec.scratch;

const scratch_align: usize = 16;

const fill_stale: u8 = 0xAB;
const stale_bytes: usize = 16;
const arena_bytes_large: usize = 128;
const arena_bytes_small: usize = 64;

test "fw_imgdec.scratch.alloc: partial-capacity OOM" {
    var buf: [32]u8 = @splat(0);
    var arena = fw_imgdec.Scratch{ .base = &buf, .cap = buf.len };

    const first = scratch.alloc(&arena, 16);
    try std.testing.expect(first != null);
    try std.testing.expectEqual(@as(usize, 16), arena.offset);
    try std.testing.expectEqual(@as(usize, 1), arena.live);

    const second = scratch.alloc(&arena, 32);
    try std.testing.expect(second == null);
    try std.testing.expectEqual(@as(usize, 16), arena.offset);
    try std.testing.expectEqual(@as(usize, 1), arena.live);

    scratch.free(&arena, first);
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
    try std.testing.expectEqual(@as(usize, 0), arena.live);
}

test "fw_imgdec.scratch.realloc: non-null ptr, success + copy > 0" {
    var buf: [arena_bytes_large]u8 = @splat(0);
    var arena = fw_imgdec.Scratch{ .base = &buf, .cap = buf.len };

    const old_blk = scratch.alloc(&arena, 16);
    try std.testing.expect(old_blk != null);
    @memset(old_blk.?[0..stale_bytes], fill_stale);

    const new_blk = scratch.realloc(&arena, old_blk, 16, 32);
    try std.testing.expect(new_blk != null);

    for (0..16) |i| {
        try std.testing.expectEqual(@as(u8, 0xAB), new_blk.?[i]);
    }

    try std.testing.expect(@intFromPtr(new_blk.?) != @intFromPtr(old_blk.?));
    try std.testing.expectEqual(@as(usize, 1), arena.live);

    scratch.free(&arena, new_blk);
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
    try std.testing.expectEqual(@as(usize, 0), arena.live);
}

test "fw_imgdec.scratch.realloc: non-null ptr, fresh-alloc fails" {
    var buf: [32]u8 = @splat(0);
    var arena = fw_imgdec.Scratch{ .base = &buf, .cap = buf.len };

    const p = scratch.alloc(&arena, 16);
    try std.testing.expect(p != null);
    try std.testing.expectEqual(@as(usize, 16), arena.offset);

    const result = scratch.realloc(&arena, p, 16, 32);
    try std.testing.expect(result == null);
    try std.testing.expectEqual(@as(usize, 16), arena.offset);
    try std.testing.expectEqual(@as(usize, 1), arena.live);

    scratch.free(&arena, p);
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
}

test "fw_imgdec.scratch.realloc: oldsz=0 skips memcpy" {
    var buf: [arena_bytes_small]u8 = @splat(0);
    var arena = fw_imgdec.Scratch{ .base = &buf, .cap = buf.len };

    const one_blk = scratch.alloc(&arena, 1);
    try std.testing.expect(one_blk != null);
    try std.testing.expectEqual(@as(usize, scratch_align), arena.offset);
    try std.testing.expectEqual(@as(usize, 1), arena.live);

    const fresh = scratch.realloc(&arena, one_blk, 0, 16);
    try std.testing.expect(fresh != null);
    try std.testing.expectEqual(@as(usize, 1), arena.live);

    scratch.free(&arena, fresh);
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
    try std.testing.expectEqual(@as(usize, 0), arena.live);
}

test "fw_imgdec.scratch.realloc: shrink (oldsz > newsz -> copy = newsz)" {
    var buf: [arena_bytes_large]u8 = @splat(0);
    var arena = fw_imgdec.Scratch{ .base = &buf, .cap = buf.len };

    const old_blk = scratch.alloc(&arena, 32);
    try std.testing.expect(old_blk != null);
    for (0..32) |i| {
        old_blk.?[i] = @intCast(i);
    }

    const new_blk = scratch.realloc(&arena, old_blk, 32, 16);
    try std.testing.expect(new_blk != null);

    for (0..16) |i| {
        try std.testing.expectEqual(@as(u8, @intCast(i)), new_blk.?[i]);
    }
    try std.testing.expectEqual(@as(usize, 1), arena.live);

    scratch.free(&arena, new_blk);
    try std.testing.expectEqual(@as(usize, 0), arena.live);
}
