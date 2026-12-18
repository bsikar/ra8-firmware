// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_calloc_guard.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");

const k_mock_pool_capacity: usize = 256;
const k_elem_size_small: usize = 4;
const k_elem_size_medium: usize = 16;
const k_elem_count_nominal: usize = 8;
const k_elem_count_oversize: usize = 100;

const MockPool = struct {
    storage: [k_mock_pool_capacity]u8 = @splat(0),
    used: usize = 0,
    alloc_calls: usize = 0,
};

var s_mock_pool: MockPool = .{};

fn mockPoolReset() void {
    s_mock_pool = .{};
}

fn mockAllocate(pool: *MockPool, memory_ptr: *?*anyopaque, memory_size: usize) i32 {
    pool.alloc_calls += 1;
    if (pool.used + memory_size > k_mock_pool_capacity) {
        memory_ptr.* = null;
        return 1;
    }
    memory_ptr.* = &pool.storage[pool.used];
    pool.used += memory_size;
    return 0;
}

fn guardedCalloc(n: usize, size: usize) ?*anyopaque {
    if (n == 0 or size == 0) {
        return null;
    }
    if (n > (@as(usize, c.SIZE_MAX) / size)) {
        return null;
    }
    const total = n * size;
    var ptr: ?*anyopaque = null;
    if (mockAllocate(&s_mock_pool, &ptr, total) != 0) {
        return null;
    }
    const bytes: [*]u8 = @ptrCast(ptr.?);
    @memset(bytes[0..total], 0);
    return ptr;
}

test "calloc zero dimensions" {
    mockPoolReset();

    try std.testing.expect(guardedCalloc(0, k_elem_size_small) == null);
    try std.testing.expectEqual(@as(usize, 0), s_mock_pool.alloc_calls);

    try std.testing.expect(guardedCalloc(k_elem_count_nominal, 0) == null);
    try std.testing.expectEqual(@as(usize, 0), s_mock_pool.alloc_calls);

    try std.testing.expect(guardedCalloc(0, 0) == null);
}

test "calloc nominal allocation" {
    mockPoolReset();

    @memset(&s_mock_pool.storage, 0xA5);

    const ptr = guardedCalloc(k_elem_count_nominal, k_elem_size_medium);
    try std.testing.expect(ptr != null);
    try std.testing.expectEqual(@as(usize, 1), s_mock_pool.alloc_calls);
    try std.testing.expectEqual(k_elem_count_nominal * k_elem_size_medium, s_mock_pool.used);

    const bytes: [*]const u8 = @ptrCast(ptr.?);
    for (0..(k_elem_count_nominal * k_elem_size_medium)) |i| {
        try std.testing.expectEqual(@as(u8, 0), bytes[i]);
    }
}

test "calloc overflow prevention" {
    mockPoolReset();
    const size_max: usize = c.SIZE_MAX;

    try std.testing.expect(guardedCalloc(size_max, 2) == null);
    try std.testing.expectEqual(@as(usize, 0), s_mock_pool.alloc_calls);

    try std.testing.expect(guardedCalloc(2, size_max) == null);
    try std.testing.expectEqual(@as(usize, 0), s_mock_pool.alloc_calls);

    const wrap_count = (size_max / 2) + 1;
    try std.testing.expect(guardedCalloc(wrap_count, 2) == null);
    try std.testing.expectEqual(@as(usize, 0), s_mock_pool.alloc_calls);

    const wrap_count4 = (size_max / 4) + 2;
    try std.testing.expect(guardedCalloc(wrap_count4, 4) == null);
    try std.testing.expectEqual(@as(usize, 0), s_mock_pool.alloc_calls);

    const max_valid_count = size_max / k_elem_size_small;
    try std.testing.expect(guardedCalloc(max_valid_count, k_elem_size_small) == null);
    try std.testing.expectEqual(@as(usize, 1), s_mock_pool.alloc_calls);

    try std.testing.expect(guardedCalloc(max_valid_count + 1, k_elem_size_small) == null);
    try std.testing.expectEqual(@as(usize, 1), s_mock_pool.alloc_calls);
}

test "calloc pool exhaustion" {
    mockPoolReset();
    const ptr = guardedCalloc(k_elem_count_oversize, k_elem_size_small);
    try std.testing.expect(ptr == null);
    try std.testing.expectEqual(@as(usize, 1), s_mock_pool.alloc_calls);
    try std.testing.expectEqual(@as(usize, 0), s_mock_pool.used);
}
