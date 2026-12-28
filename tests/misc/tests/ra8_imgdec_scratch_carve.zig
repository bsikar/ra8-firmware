// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_imgdec_scratch_carve`.

const std = @import("std");
const c = @import("misc_flash_img_api");

const pool_bytes: usize = 1024;
const budget_bytes: u32 = 256;
const small_bytes: usize = 8;
const strong_align: u32 = 32;
const broken_align: u32 = 24;
const fill_byte: u8 = 0x5A;

var pool: [pool_bytes]u8 align(64) = @splat(0);

fn freshArena(arena: *c.FwArena) !void {
    @memset(&pool, fill_byte);
    arena.* = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_arena_init(arena, &pool, pool.len));
}

test "a carve binds the published budget and nothing more" {
    var arena: c.FwArena = .{};
    try freshArena(&arena);

    var scratch: c.FwImgdecScratch = .{};
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_imgdec_scratch_carve(&scratch, &arena, budget_bytes, c.k_ra8_imgdec_scratch_align),
    );

    try std.testing.expect(scratch.base != null);
    try std.testing.expectEqual(@as(usize, budget_bytes), scratch.cap);
    try std.testing.expectEqual(@as(usize, 0), scratch.offset);
    try std.testing.expectEqual(@as(usize, 0), scratch.live);
    try std.testing.expectEqual(@as(usize, 0), c.fw_imgdec_scratch_high_water(&scratch));

    var remaining: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_arena_remaining(&arena, &remaining));
    try std.testing.expectEqual(@as(u32, pool_bytes - budget_bytes), remaining);
}

test "the carved block is the scratch's whole store" {
    var arena: c.FwArena = .{};
    try freshArena(&arena);

    var scratch: c.FwImgdecScratch = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_imgdec_scratch_carve(&scratch, &arena, budget_bytes, 0));

    const whole = c.fw_imgdec_scratch_alloc(&scratch, budget_bytes);
    try std.testing.expect(whole != null);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(scratch.base)), whole);

    try std.testing.expect(c.fw_imgdec_scratch_alloc(&scratch, small_bytes) == null);

    c.fw_imgdec_scratch_free(&scratch, whole);
    try std.testing.expectEqual(@as(usize, 0), scratch.offset);
    try std.testing.expect(c.fw_imgdec_scratch_alloc(&scratch, budget_bytes) != null);

    var remaining: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_arena_remaining(&arena, &remaining));
    try std.testing.expectEqual(@as(u32, pool_bytes - budget_bytes), remaining);
}

test "a zero alignment means the contract's block alignment" {
    var arena: c.FwArena = .{};
    try freshArena(&arena);

    var taken: ?*anyopaque = null;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_arena_carve(&arena, 1, 1, &taken));

    var scratch: c.FwImgdecScratch = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_imgdec_scratch_carve(&scratch, &arena, budget_bytes, 0));

    const addr = @intFromPtr(scratch.base);
    try std.testing.expectEqual(@as(usize, 0), addr % c.k_ra8_imgdec_scratch_align);
}

test "a missing record, arena or budget is refused" {
    var arena: c.FwArena = .{};
    try freshArena(&arena);

    var scratch: c.FwImgdecScratch = .{};
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_imgdec_scratch_carve(null, &arena, budget_bytes, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.fw_imgdec_scratch_carve(&scratch, null, budget_bytes, 0));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.fw_imgdec_scratch_carve(&scratch, &arena, 0, 0));

    var remaining: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_arena_remaining(&arena, &remaining));
    try std.testing.expectEqual(@as(u32, pool_bytes), remaining);
}

test "an alignment stronger than the blocks is refused, not faked" {
    var arena: c.FwArena = .{};
    try freshArena(&arena);

    var scratch: c.FwImgdecScratch = .{};
    try std.testing.expectEqual(
        c.k_ra8_err_not_supported,
        c.fw_imgdec_scratch_carve(&scratch, &arena, budget_bytes, strong_align),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.fw_imgdec_scratch_carve(&scratch, &arena, budget_bytes, broken_align),
    );

    var remaining: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_arena_remaining(&arena, &remaining));
    try std.testing.expectEqual(@as(u32, pool_bytes), remaining);
}

test "a budget the arena cannot hold is reported as no memory" {
    var arena: c.FwArena = .{};
    try freshArena(&arena);

    var scratch: c.FwImgdecScratch = .{};
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.fw_imgdec_scratch_carve(&scratch, &arena, @as(u32, pool.len) + 1, 0),
    );

    var remaining: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_arena_remaining(&arena, &remaining));
    try std.testing.expectEqual(@as(u32, pool_bytes), remaining);
}

test "a refused carve leaves no usable scratch behind" {
    var arena: c.FwArena = .{};
    try freshArena(&arena);

    var scratch: c.FwImgdecScratch = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_imgdec_scratch_carve(&scratch, &arena, budget_bytes, 0));
    try std.testing.expect(c.fw_imgdec_scratch_alloc(&scratch, small_bytes) != null);

    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.fw_imgdec_scratch_carve(&scratch, &arena, @intCast(pool.len), 0),
    );

    try std.testing.expect(scratch.base == null);
    try std.testing.expectEqual(@as(usize, 0), scratch.cap);
    try std.testing.expectEqual(@as(usize, 0), scratch.live);
    try std.testing.expect(c.fw_imgdec_scratch_alloc(&scratch, small_bytes) == null);
}

test "two backends carve side by side without overlapping" {
    var arena: c.FwArena = .{};
    try freshArena(&arena);

    var first: c.FwImgdecScratch = .{};
    var second: c.FwImgdecScratch = .{};

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_imgdec_scratch_carve(&first, &arena, budget_bytes, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_imgdec_scratch_carve(&second, &arena, budget_bytes, 0));

    try std.testing.expect(@intFromPtr(second.base) >= @intFromPtr(first.base) + first.cap);

    const a = c.fw_imgdec_scratch_alloc(&first, budget_bytes);
    const b = c.fw_imgdec_scratch_alloc(&second, budget_bytes);
    try std.testing.expect(a != null);
    try std.testing.expect(b != null);
    try std.testing.expect(@intFromPtr(a.?) + budget_bytes <= @intFromPtr(b.?));

    var remaining: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_arena_remaining(&arena, &remaining));
    try std.testing.expectEqual(@as(u32, pool_bytes - (2 * budget_bytes)), remaining);
}

test "the scratch peak measures the carve, the arena measures the carve out" {
    var arena: c.FwArena = .{};
    try freshArena(&arena);

    var scratch: c.FwImgdecScratch = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_imgdec_scratch_carve(&scratch, &arena, budget_bytes, 0));

    try std.testing.expect(c.fw_imgdec_scratch_alloc(&scratch, small_bytes) != null);
    try std.testing.expectEqual(@as(usize, c.k_ra8_imgdec_scratch_align), c.fw_imgdec_scratch_high_water(&scratch));

    var peak: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_arena_high_water(&arena, &peak));
    try std.testing.expectEqual(budget_bytes, peak);
}
