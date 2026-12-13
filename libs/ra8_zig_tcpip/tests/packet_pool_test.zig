//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for `PacketPool` and `HandleQueue`.

const std = @import("std");
const testing = std.testing;
const net = @import("ra8_zig_tcpip");

test "PacketPool allocates, copies, slices, and rejects exhaustion" {
    var pool = net.PacketPool(4, 64).init();
    try testing.expectEqual(@as(usize, 4), pool.capacity());
    try testing.expectEqual(@as(usize, 0), pool.usedCount());
    try testing.expectEqual(@as(usize, 4), pool.freeCount());

    const h0 = try pool.allocCopy("hello");
    const h1 = try pool.allocCopy("world");
    const h2 = try pool.alloc();
    const h3 = try pool.alloc();

    try testing.expectEqualStrings("hello", try pool.slice(h0));
    try testing.expectEqualStrings("world", try pool.slice(h1));
    try testing.expectEqual(@as(usize, 4), pool.usedCount());
    try testing.expectEqual(@as(usize, 0), pool.freeCount());

    try testing.expectError(error.PoolExhausted, pool.alloc());
    try testing.expectEqual(@as(u32, 1), pool.alloc_failures);

    try pool.free(h1);
    try testing.expectEqual(@as(usize, 3), pool.usedCount());
    const h4 = try pool.allocCopy("reused");
    try testing.expectEqualStrings("reused", try pool.slice(h4));
    try testing.expect(!h4.eql(h1)); // generation bumped

    try pool.free(h0);
    try pool.free(h2);
    try pool.free(h3);
    try pool.free(h4);
    try testing.expectEqual(@as(usize, 0), pool.usedCount());
}

test "PacketPool detects double-free, stale handles, and oversize writes" {
    var pool = net.PacketPool(2, 32).init();
    const h = try pool.allocCopy("abc");
    try pool.free(h);

    try testing.expect(!pool.isValid(h));
    try testing.expectError(error.InvalidHandle, pool.free(h));
    try testing.expectError(error.InvalidHandle, pool.slice(h));

    const h2 = try pool.alloc();
    try testing.expect(h2.index == h.index);
    try testing.expect(h2.generation != h.generation);
    try testing.expectError(error.InvalidHandle, pool.slice(h));

    const big: [33]u8 = @splat(0xaa);
    try testing.expectError(error.BufferTooSmall, pool.allocCopy(&big));
    try testing.expectError(error.BufferTooSmall, pool.setLen(h2, 33));

    pool.reset();
    try testing.expectEqual(@as(usize, 0), pool.usedCount());
    try testing.expectError(error.InvalidHandle, pool.slice(h2));
}

test "HandleQueue FIFO ordering, wraparound, and capacity enforcement" {
    var q: net.packet_pool.HandleQueue(3) = .{};
    try testing.expect(q.isEmpty());
    try testing.expectEqual(@as(?net.packet_pool.Handle, null), q.pop());

    const a: net.packet_pool.Handle = .{ .index = 0, .generation = 1 };
    const b: net.packet_pool.Handle = .{ .index = 1, .generation = 1 };
    const c: net.packet_pool.Handle = .{ .index = 2, .generation = 1 };
    const d: net.packet_pool.Handle = .{ .index = 3, .generation = 1 };

    try q.push(a);
    try q.push(b);
    try q.push(c);
    try testing.expect(q.isFull());
    try testing.expectError(error.QueueFull, q.push(d));

    try testing.expect(q.pop().?.eql(a));
    try q.push(d);
    try testing.expect(q.pop().?.eql(b));
    try testing.expect(q.pop().?.eql(c));
    try testing.expect(q.pop().?.eql(d));
    try testing.expect(q.isEmpty());
}
