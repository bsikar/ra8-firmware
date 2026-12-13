// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_imgdec_scratch_carve.c`.

const std = @import("std");
const c = @import("c");

const k_pool_bytes: usize = 1024;
const k_budget_bytes: u32 = 256;
const k_small_bytes: usize = 8;
const k_strong_align: u32 = 32;
const k_broken_align: u32 = 24;
const k_fill_byte: u8 = 0x5A;

var g_pool: [k_pool_bytes]u8 align(64) = @splat(0);

fn internalFreshArena(arena: *c.ra8_arena_t) !void {
    @memset(&g_pool, k_fill_byte);
    arena.* = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_init(arena, &g_pool, g_pool.len));
}

test "a carve binds the published budget and nothing more" {
    var arena: c.ra8_arena_t = .{};
    try internalFreshArena(&arena);

    var scratch: c.ra8_imgdec_scratch_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_imgdec_scratch_carve(&scratch, &arena, k_budget_bytes, c.k_ra8_imgdec_scratch_align),
    );

    try std.testing.expect(scratch.base != null);
    try std.testing.expectEqual(@as(usize, k_budget_bytes), scratch.cap);
    try std.testing.expectEqual(@as(usize, 0), scratch.offset);
    try std.testing.expectEqual(@as(usize, 0), scratch.live);
    try std.testing.expectEqual(@as(usize, 0), c.ra8_imgdec_scratch_high_water(&scratch));

    var remaining: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&arena, &remaining));
    try std.testing.expectEqual(@as(u32, k_pool_bytes - k_budget_bytes), remaining);
}

test "the carved block is the scratch's whole store" {
    var arena: c.ra8_arena_t = .{};
    try internalFreshArena(&arena);

    var scratch: c.ra8_imgdec_scratch_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_scratch_carve(&scratch, &arena, k_budget_bytes, 0));

    const whole = c.ra8_imgdec_scratch_alloc(&scratch, k_budget_bytes);
    try std.testing.expect(whole != null);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(scratch.base)), whole);

    try std.testing.expect(c.ra8_imgdec_scratch_alloc(&scratch, k_small_bytes) == null);

    c.ra8_imgdec_scratch_free(&scratch, whole);
    try std.testing.expectEqual(@as(usize, 0), scratch.offset);
    try std.testing.expect(c.ra8_imgdec_scratch_alloc(&scratch, k_budget_bytes) != null);

    var remaining: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&arena, &remaining));
    try std.testing.expectEqual(@as(u32, k_pool_bytes - k_budget_bytes), remaining);
}

test "a zero alignment means the contract's block alignment" {
    var arena: c.ra8_arena_t = .{};
    try internalFreshArena(&arena);

    var taken: ?*anyopaque = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_carve(&arena, 1, 1, &taken));

    var scratch: c.ra8_imgdec_scratch_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_scratch_carve(&scratch, &arena, k_budget_bytes, 0));

    const addr = @intFromPtr(scratch.base);
    try std.testing.expectEqual(@as(usize, 0), addr % c.k_ra8_imgdec_scratch_align);
}

test "a missing record, arena or budget is refused" {
    var arena: c.ra8_arena_t = .{};
    try internalFreshArena(&arena);

    var scratch: c.ra8_imgdec_scratch_t = .{};
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_imgdec_scratch_carve(null, &arena, k_budget_bytes, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_imgdec_scratch_carve(&scratch, null, k_budget_bytes, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_imgdec_scratch_carve(&scratch, &arena, 0, 0));

    var remaining: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&arena, &remaining));
    try std.testing.expectEqual(@as(u32, k_pool_bytes), remaining);
}

test "an alignment stronger than the blocks is refused, not faked" {
    var arena: c.ra8_arena_t = .{};
    try internalFreshArena(&arena);

    var scratch: c.ra8_imgdec_scratch_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.ra8_imgdec_scratch_carve(&scratch, &arena, k_budget_bytes, k_strong_align),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_imgdec_scratch_carve(&scratch, &arena, k_budget_bytes, k_broken_align),
    );

    var remaining: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&arena, &remaining));
    try std.testing.expectEqual(@as(u32, k_pool_bytes), remaining);
}

test "a budget the arena cannot hold is reported as no memory" {
    var arena: c.ra8_arena_t = .{};
    try internalFreshArena(&arena);

    var scratch: c.ra8_imgdec_scratch_t = .{};
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.ra8_imgdec_scratch_carve(&scratch, &arena, @as(u32, g_pool.len) + 1, 0),
    );

    var remaining: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&arena, &remaining));
    try std.testing.expectEqual(@as(u32, k_pool_bytes), remaining);
}

test "a refused carve leaves no usable scratch behind" {
    var arena: c.ra8_arena_t = .{};
    try internalFreshArena(&arena);

    var scratch: c.ra8_imgdec_scratch_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_scratch_carve(&scratch, &arena, k_budget_bytes, 0));
    try std.testing.expect(c.ra8_imgdec_scratch_alloc(&scratch, k_small_bytes) != null);

    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.ra8_imgdec_scratch_carve(&scratch, &arena, @intCast(g_pool.len), 0),
    );

    try std.testing.expect(scratch.base == null);
    try std.testing.expectEqual(@as(usize, 0), scratch.cap);
    try std.testing.expectEqual(@as(usize, 0), scratch.live);
    try std.testing.expect(c.ra8_imgdec_scratch_alloc(&scratch, k_small_bytes) == null);
}

test "two backends carve side by side without overlapping" {
    var arena: c.ra8_arena_t = .{};
    try internalFreshArena(&arena);

    var first: c.ra8_imgdec_scratch_t = .{};
    var second: c.ra8_imgdec_scratch_t = .{};

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_scratch_carve(&first, &arena, k_budget_bytes, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_scratch_carve(&second, &arena, k_budget_bytes, 0));

    try std.testing.expect(@intFromPtr(second.base) >= @intFromPtr(first.base) + first.cap);

    const a = c.ra8_imgdec_scratch_alloc(&first, k_budget_bytes);
    const b = c.ra8_imgdec_scratch_alloc(&second, k_budget_bytes);
    try std.testing.expect(a != null);
    try std.testing.expect(b != null);
    try std.testing.expect(@intFromPtr(a.?) + k_budget_bytes <= @intFromPtr(b.?));

    var remaining: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_remaining(&arena, &remaining));
    try std.testing.expectEqual(@as(u32, k_pool_bytes - (2 * k_budget_bytes)), remaining);
}

test "the scratch peak measures the carve, the arena measures the carve out" {
    var arena: c.ra8_arena_t = .{};
    try internalFreshArena(&arena);

    var scratch: c.ra8_imgdec_scratch_t = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_scratch_carve(&scratch, &arena, k_budget_bytes, 0));

    try std.testing.expect(c.ra8_imgdec_scratch_alloc(&scratch, k_small_bytes) != null);
    try std.testing.expectEqual(@as(usize, c.k_ra8_imgdec_scratch_align), c.ra8_imgdec_scratch_high_water(&scratch));

    var peak: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_arena_high_water(&arena, &peak));
    try std.testing.expectEqual(k_budget_bytes, peak);
}
