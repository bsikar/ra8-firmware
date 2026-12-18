//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Static, bounded, zero-heap fixed-size packet buffer pool with generational
//! handles and a bounded FIFO packet handle queue.

const std = @import("std");
const types = @import("types.zig");

/// Generational handle referencing a slot inside a `PacketPool`.
pub const Handle = struct {
    index: u16,
    generation: u16,

    pub fn eql(self: Handle, other: Handle) bool {
        return self.index == other.index and self.generation == other.generation;
    }
};

/// Fixed-capacity static packet buffer pool.
/// Every allocation is O(1) bounded without heap allocation or recursion.
pub fn PacketPool(comptime slot_count: usize, comptime slot_size: usize) type {
    comptime {
        std.debug.assert(slot_count > 0 and slot_count <= 4096);
        std.debug.assert(slot_size >= types.ethernet_header_len and slot_size <= 65535);
    }

    return struct {
        const Self = @This();
        pub const max_slots: usize = slot_count;
        pub const max_slot_bytes: usize = slot_size;

        const Slot = struct {
            in_use: bool = false,
            generation: u16 = 1,
            len: u16 = 0,
            data: [slot_size]u8 = @splat(0),
        };

        slots: [slot_count]Slot = @splat(.{}),
        used: usize = 0,
        peak_used: usize = 0,
        alloc_failures: u32 = 0,

        pub fn init() Self {
            return .{};
        }

        /// Reset all slots to free while bumping generations to invalidate stale handles.
        pub fn reset(self: *Self) void {
            for (&self.slots) |*slot| {
                slot.in_use = false;
                slot.len = 0;
                slot.generation = nextGen(slot.generation);
            }
            self.used = 0;
        }

        pub fn capacity(_: *const Self) usize {
            return slot_count;
        }

        pub fn usedCount(self: *const Self) usize {
            return self.used;
        }

        pub fn freeCount(self: *const Self) usize {
            return slot_count - self.used;
        }

        /// Allocate an empty packet slot.
        pub fn alloc(self: *Self) types.Error!Handle {
            for (&self.slots, 0..) |*slot, i| {
                if (!slot.in_use) {
                    slot.in_use = true;
                    slot.len = 0;
                    self.used += 1;
                    if (self.used > self.peak_used) {
                        self.peak_used = self.used;
                    }
                    return .{
                        .index = @intCast(i),
                        .generation = slot.generation,
                    };
                }
            }
            self.alloc_failures +|= 1;
            return error.PoolExhausted;
        }

        /// Allocate a slot and copy `bytes` into it.
        pub fn allocCopy(self: *Self, bytes: []const u8) types.Error!Handle {
            if (bytes.len > slot_size) return error.BufferTooSmall;
            const handle = try self.alloc();
            const slot = &self.slots[handle.index];
            @memcpy(slot.data[0..bytes.len], bytes);
            slot.len = @intCast(bytes.len);
            return handle;
        }

        /// Validate handle and release its slot. Rejects double-free or stale handles.
        pub fn free(self: *Self, handle: Handle) types.Error!void {
            const slot = try self.getSlotMut(handle);
            slot.in_use = false;
            slot.len = 0;
            slot.generation = nextGen(slot.generation);
            std.debug.assert(self.used > 0);
            self.used -= 1;
        }

        /// Read-only view of the live bytes in the slot.
        pub fn slice(self: *const Self, handle: Handle) types.Error![]const u8 {
            const slot = try self.getSlotConst(handle);
            return slot.data[0..slot.len];
        }

        /// Mutable view of the full backing buffer of the slot.
        pub fn bufferMut(self: *Self, handle: Handle) types.Error![]u8 {
            const slot = try self.getSlotMut(handle);
            return &slot.data;
        }

        /// Update the live byte length of a slot after writing into `bufferMut`.
        pub fn setLen(self: *Self, handle: Handle, len: usize) types.Error!void {
            if (len > slot_size) return error.BufferTooSmall;
            const slot = try self.getSlotMut(handle);
            slot.len = @intCast(len);
        }

        pub fn isValid(self: *const Self, handle: Handle) bool {
            if (handle.index >= slot_count) return false;
            const slot = &self.slots[handle.index];
            return slot.in_use and slot.generation == handle.generation;
        }

        fn getSlotConst(self: *const Self, handle: Handle) types.Error!*const Slot {
            if (handle.index >= slot_count) return error.InvalidHandle;
            const slot = &self.slots[handle.index];
            if (!slot.in_use or slot.generation != handle.generation) {
                return error.InvalidHandle;
            }
            return slot;
        }

        fn getSlotMut(self: *Self, handle: Handle) types.Error!*Slot {
            if (handle.index >= slot_count) return error.InvalidHandle;
            const slot = &self.slots[handle.index];
            if (!slot.in_use or slot.generation != handle.generation) {
                return error.InvalidHandle;
            }
            return slot;
        }

        fn nextGen(gen: u16) u16 {
            const next = gen +% 1;
            return if (next == 0) 1 else next;
        }
    };
}

/// Fixed-capacity FIFO queue of `Handle`s.
pub fn HandleQueue(comptime cap: usize) type {
    comptime std.debug.assert(cap > 0 and cap <= 4096);
    return struct {
        const Self = @This();

        items: [cap]Handle = undefined,
        head: usize = 0,
        tail: usize = 0,
        len: usize = 0,

        pub fn count(self: *const Self) usize {
            return self.len;
        }

        pub fn isEmpty(self: *const Self) bool {
            return self.len == 0;
        }

        pub fn isFull(self: *const Self) bool {
            return self.len >= cap;
        }

        pub fn push(self: *Self, handle: Handle) types.Error!void {
            if (self.isFull()) return error.QueueFull;
            self.items[self.tail] = handle;
            self.tail = (self.tail + 1) % cap;
            self.len += 1;
        }

        pub fn pop(self: *Self) ?Handle {
            if (self.isEmpty()) return null;
            const handle = self.items[self.head];
            self.head = (self.head + 1) % cap;
            self.len -= 1;
            return handle;
        }

        pub fn clear(self: *Self) void {
            self.head = 0;
            self.tail = 0;
            self.len = 0;
        }
    };
}

/// Default pool sized for embedded RA8 Ethernet (16 x 1518-byte frames ~= 24 KiB).
pub const DefaultPacketPool = PacketPool(16, types.ethernet_frame_max);

// --- tests ---

const testing = std.testing;

test "PacketPool allocates, copies, slices, and rejects exhaustion" {
    var pool = PacketPool(4, 64).init();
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
    var pool = PacketPool(2, 32).init();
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
    var q: HandleQueue(3) = .{};
    try testing.expect(q.isEmpty());
    try testing.expectEqual(@as(?Handle, null), q.pop());

    const a: Handle = .{ .index = 0, .generation = 1 };
    const b: Handle = .{ .index = 1, .generation = 1 };
    const c: Handle = .{ .index = 2, .generation = 1 };
    const d: Handle = .{ .index = 3, .generation = 1 };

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
