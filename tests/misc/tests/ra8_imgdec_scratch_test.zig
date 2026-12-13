// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_imgdec_scratch.c`.

const std = @import("std");
const c = @import("c");

const k_store_bytes: usize = 256;
const k_small_bytes: usize = 8;
const k_fill_byte: u8 = 0xA5;

var g_store: [k_store_bytes]u8 = @splat(0);

fn internalFresh(scratch: *c.ra8_imgdec_scratch_t) !void {
    @memset(&g_store, k_fill_byte);
    scratch.* = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_imgdec_scratch_init(scratch, &g_store, g_store.len));
}

test "init refuses a missing record, store or capacity" {
    var scratch: c.ra8_imgdec_scratch_t = .{};

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_imgdec_scratch_init(null, &g_store, g_store.len));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_imgdec_scratch_init(&scratch, null, g_store.len));
    try std.testing.expectEqual(c.k_ra8_err_invalid_size, c.ra8_imgdec_scratch_init(&scratch, &g_store, 0));

    try std.testing.expect(scratch.base == null);
    try std.testing.expectEqual(@as(usize, 0), scratch.cap);
}

test "every block is alignment-rounded and inside the store" {
    var scratch: c.ra8_imgdec_scratch_t = .{};
    try internalFresh(&scratch);

    const first = c.ra8_imgdec_scratch_alloc(&scratch, k_small_bytes);
    try std.testing.expect(first != null);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&g_store)), first);

    const second = c.ra8_imgdec_scratch_alloc(&scratch, k_small_bytes);
    try std.testing.expect(second != null);

    const gap = @intFromPtr(second.?) - @intFromPtr(first.?);
    try std.testing.expectEqual(@as(usize, c.k_ra8_imgdec_scratch_align), gap);
    try std.testing.expectEqual(@as(usize, 2), scratch.live);
    try std.testing.expectEqual(@as(usize, 2 * c.k_ra8_imgdec_scratch_align), scratch.offset);
}

test "a request past the capacity is refused, not clamped" {
    var scratch: c.ra8_imgdec_scratch_t = .{};
    try internalFresh(&scratch);

    try std.testing.expect(c.ra8_imgdec_scratch_alloc(&scratch, 0) == null);
    try std.testing.expect(c.ra8_imgdec_scratch_alloc(null, k_small_bytes) == null);
    try std.testing.expect(c.ra8_imgdec_scratch_alloc(&scratch, g_store.len + 1) == null);
    try std.testing.expect(c.ra8_imgdec_scratch_alloc(&scratch, std.math.maxInt(usize)) == null);

    try std.testing.expectEqual(@as(usize, 0), scratch.offset);
    try std.testing.expectEqual(@as(usize, 0), scratch.live);

    try std.testing.expect(c.ra8_imgdec_scratch_alloc(&scratch, g_store.len) != null);
    try std.testing.expect(c.ra8_imgdec_scratch_alloc(&scratch, k_small_bytes) == null);
}

test "the cursor rewinds only when the last block is released" {
    var scratch: c.ra8_imgdec_scratch_t = .{};
    try internalFresh(&scratch);

    const a = c.ra8_imgdec_scratch_alloc(&scratch, k_small_bytes);
    const b = c.ra8_imgdec_scratch_alloc(&scratch, k_small_bytes);
    try std.testing.expect(a != null);
    try std.testing.expect(b != null);

    c.ra8_imgdec_scratch_free(&scratch, a);
    try std.testing.expectEqual(@as(usize, 1), scratch.live);
    try std.testing.expect(scratch.offset != 0);

    c.ra8_imgdec_scratch_free(&scratch, b);
    try std.testing.expectEqual(@as(usize, 0), scratch.live);
    try std.testing.expectEqual(@as(usize, 0), scratch.offset);

    c.ra8_imgdec_scratch_free(&scratch, b);
    c.ra8_imgdec_scratch_free(&scratch, null);
    c.ra8_imgdec_scratch_free(null, b);
    try std.testing.expectEqual(@as(usize, 0), scratch.live);
}

test "calloc zeroes its block and refuses an overflowing product" {
    var scratch: c.ra8_imgdec_scratch_t = .{};
    try internalFresh(&scratch);

    const raw = c.ra8_imgdec_scratch_calloc(&scratch, 4, 4);
    try std.testing.expect(raw != null);
    const block: [*]const u8 = @ptrCast(raw.?);

    var all_zero = true;
    for (0..16) |i| {
        if (block[i] != 0) all_zero = false;
    }
    try std.testing.expect(all_zero);

    try std.testing.expect(c.ra8_imgdec_scratch_calloc(&scratch, 0, 4) == null);
    try std.testing.expect(c.ra8_imgdec_scratch_calloc(&scratch, 4, 0) == null);
    try std.testing.expect(c.ra8_imgdec_scratch_calloc(&scratch, std.math.maxInt(usize), 2) == null);
    try std.testing.expectEqual(@as(usize, 1), scratch.live);
}

test "realloc carries the old contents and drops the old block" {
    var scratch: c.ra8_imgdec_scratch_t = .{};
    try internalFresh(&scratch);

    const first_raw = c.ra8_imgdec_scratch_alloc(&scratch, k_small_bytes);
    try std.testing.expect(first_raw != null);
    const first: [*]u8 = @ptrCast(first_raw.?);
    for (0..k_small_bytes) |i| {
        first[i] = @truncate(i + 1);
    }

    const grown_raw = c.ra8_imgdec_scratch_realloc(&scratch, first_raw, k_small_bytes, 64);
    try std.testing.expect(grown_raw != null);
    try std.testing.expect(grown_raw != first_raw);
    try std.testing.expectEqual(@as(usize, 1), scratch.live);

    const grown: [*]const u8 = @ptrCast(grown_raw.?);
    var carried = true;
    for (0..k_small_bytes) |i| {
        if (grown[i] != @as(u8, @truncate(i + 1))) carried = false;
    }
    try std.testing.expect(carried);

    try std.testing.expect(c.ra8_imgdec_scratch_realloc(&scratch, null, 0, k_small_bytes) != null);
    try std.testing.expect(c.ra8_imgdec_scratch_realloc(&scratch, grown_raw, 64, 0) == null);
}

test "a refused grow leaves the old block and the scratch intact" {
    var scratch: c.ra8_imgdec_scratch_t = .{};
    try internalFresh(&scratch);

    const held_raw = c.ra8_imgdec_scratch_alloc(&scratch, k_small_bytes);
    try std.testing.expect(held_raw != null);
    const held: [*]u8 = @ptrCast(held_raw.?);
    held[0] = k_fill_byte;

    const before = scratch.offset;

    try std.testing.expect(c.ra8_imgdec_scratch_realloc(&scratch, held_raw, k_small_bytes, g_store.len) == null);
    try std.testing.expectEqual(before, scratch.offset);
    try std.testing.expectEqual(@as(usize, 1), scratch.live);
    try std.testing.expectEqual(k_fill_byte, held[0]);
}

test "the peak survives a reset, the occupancy does not" {
    var scratch: c.ra8_imgdec_scratch_t = .{};
    try internalFresh(&scratch);

    try std.testing.expectEqual(@as(usize, 0), c.ra8_imgdec_scratch_high_water(&scratch));
    try std.testing.expectEqual(@as(usize, 0), c.ra8_imgdec_scratch_high_water(null));

    try std.testing.expect(c.ra8_imgdec_scratch_alloc(&scratch, 64) != null);
    try std.testing.expect(c.ra8_imgdec_scratch_alloc(&scratch, 64) != null);
    const peak = c.ra8_imgdec_scratch_high_water(&scratch);
    try std.testing.expectEqual(@as(usize, 128), peak);

    c.ra8_imgdec_scratch_reset(&scratch);
    try std.testing.expectEqual(@as(usize, 0), scratch.offset);
    try std.testing.expectEqual(@as(usize, 0), scratch.live);
    try std.testing.expectEqual(peak, c.ra8_imgdec_scratch_high_water(&scratch));

    try std.testing.expect(c.ra8_imgdec_scratch_alloc(&scratch, k_small_bytes) != null);
    try std.testing.expectEqual(peak, c.ra8_imgdec_scratch_high_water(&scratch));

    c.ra8_imgdec_scratch_reset(null);
}

test "a drained scratch hands the same bytes out again" {
    var scratch: c.ra8_imgdec_scratch_t = .{};
    try internalFresh(&scratch);

    const first = c.ra8_imgdec_scratch_alloc(&scratch, g_store.len);
    try std.testing.expect(first != null);
    try std.testing.expect(c.ra8_imgdec_scratch_alloc(&scratch, k_small_bytes) == null);

    c.ra8_imgdec_scratch_free(&scratch, first);

    const second = c.ra8_imgdec_scratch_alloc(&scratch, g_store.len);
    try std.testing.expect(second != null);
    try std.testing.expectEqual(first, second);
}
