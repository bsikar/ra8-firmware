//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding bounded bump arena allocator with alignment, checkpoint/rewind,
//! and high-water-mark accounting. All DOM, CSS, layout box, and display-list
//! allocations draw from caller-provided static storage with zero heap usage.

const std = @import("std");

pub const Error = error{
    OutOfMemory,
};

pub const Checkpoint = struct {
    offset: usize,
};

pub const FixedArena = struct {
    buf: []u8,
    offset: usize = 0,
    high_water: usize = 0,

    pub fn init(buffer: []u8) FixedArena {
        return .{
            .buf = buffer,
            .offset = 0,
            .high_water = 0,
        };
    }

    pub fn reset(self: *FixedArena) void {
        self.offset = 0;
    }

    pub fn checkpoint(self: *const FixedArena) Checkpoint {
        return .{ .offset = self.offset };
    }

    pub fn rewind(self: *FixedArena, cp: Checkpoint) void {
        if (cp.offset <= self.offset) {
            self.offset = cp.offset;
        }
    }

    pub fn used(self: *const FixedArena) usize {
        return self.offset;
    }

    pub fn remaining(self: *const FixedArena) usize {
        return self.buf.len - self.offset;
    }

    pub fn highWater(self: *const FixedArena) usize {
        return self.high_water;
    }

    pub fn allocBytes(self: *FixedArena, len: usize, comptime alignment: usize) Error![]u8 {
        comptime std.debug.assert(std.math.isPowerOfTwo(alignment));
        if (len == 0) return self.buf[self.offset..self.offset];
        const base_addr = @intFromPtr(self.buf.ptr);
        const cur_addr = base_addr + self.offset;
        const aligned_addr = std.mem.alignForward(usize, cur_addr, alignment);
        const aligned_off = aligned_addr - base_addr;
        const end_off = std.math.add(usize, aligned_off, len) catch return error.OutOfMemory;
        if (end_off > self.buf.len) return error.OutOfMemory;
        self.offset = end_off;
        if (end_off > self.high_water) self.high_water = end_off;
        return self.buf[aligned_off..end_off];
    }

    pub fn create(self: *FixedArena, comptime T: type) Error!*T {
        const bytes = try self.allocBytes(@sizeOf(T), @alignOf(T));
        const ptr: *T = @ptrCast(@alignCast(bytes.ptr));
        return ptr;
    }

    pub fn alloc(self: *FixedArena, comptime T: type, count: usize) Error![]T {
        if (count == 0) return &.{};
        const total = std.math.mul(usize, @sizeOf(T), count) catch return error.OutOfMemory;
        const bytes = try self.allocBytes(total, @alignOf(T));
        const ptr: [*]T = @ptrCast(@alignCast(bytes.ptr));
        return ptr[0..count];
    }

    pub fn dupe(self: *FixedArena, comptime T: type, src: []const T) Error![]T {
        const dst = try self.alloc(T, src.len);
        @memcpy(dst, src);
        return dst;
    }

    /// Arena-backed dynamic growable list (bounded by arena capacity, no free).
    pub fn List(comptime T: type) type {
        return struct {
            items: []T = &.{},
            cap: usize = 0,

            const Self = @This();

            pub fn append(self: *Self, arena: *FixedArena, item: T) Error!void {
                if (self.items.len == self.cap) {
                    const new_cap: usize = if (self.cap == 0) 8 else self.cap * 2;
                    const new_buf = try arena.alloc(T, new_cap);
                    if (self.items.len > 0) {
                        @memcpy(new_buf[0..self.items.len], self.items);
                    }
                    self.items = new_buf[0..self.items.len];
                    self.cap = new_cap;
                }
                const full: [*]T = self.items.ptr;
                full[self.items.len] = item;
                self.items = full[0 .. self.items.len + 1];
            }

            pub fn appendSlice(self: *Self, arena: *FixedArena, slice: []const T) Error!void {
                if (slice.len == 0) return;
                if (self.items.len + slice.len > self.cap) {
                    var new_cap: usize = if (self.cap == 0) 8 else self.cap * 2;
                    while (new_cap < self.items.len + slice.len) {
                        new_cap = std.math.mul(usize, new_cap, 2) catch return error.OutOfMemory;
                    }
                    const new_buf = try arena.alloc(T, new_cap);
                    if (self.items.len > 0) {
                        @memcpy(new_buf[0..self.items.len], self.items);
                    }
                    self.items = new_buf[0..self.items.len];
                    self.cap = new_cap;
                }
                const full: [*]T = self.items.ptr;
                @memcpy(full[self.items.len .. self.items.len + slice.len], slice);
                self.items = full[0 .. self.items.len + slice.len];
            }

            pub fn clearRetainingCapacity(self: *Self) void {
                self.items = self.items[0..0];
            }
        };
    }
};

test "FixedArena aligns, rewinds, tracks high-water, and bounds OOM" {
    var backing: [128]u8 align(16) = undefined;
    var a = FixedArena.init(&backing);

    _ = try a.alloc(u8, 3);
    const cp = a.checkpoint();
    const ints = try a.alloc(u32, 4);
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(ints.ptr) % @alignOf(u32));
    try std.testing.expectEqual(@as(usize, 20), a.used());

    a.rewind(cp);
    try std.testing.expectEqual(@as(usize, 3), a.used());
    try std.testing.expectEqual(@as(usize, 20), a.highWater());

    try std.testing.expectError(error.OutOfMemory, a.alloc(u8, 256));
}
