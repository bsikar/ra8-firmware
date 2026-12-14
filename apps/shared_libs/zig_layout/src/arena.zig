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

    pub noinline fn allocBytesAligned(self: *FixedArena, len: usize, alignment: usize) Error![]u8 {
        if (len == 0) return self.buf[self.offset..self.offset];
        const base_addr = @intFromPtr(self.buf.ptr);
        const cur_addr = base_addr + self.offset;
        const aligned_addr = (cur_addr + alignment - 1) & ~(alignment - 1);
        const aligned_off = aligned_addr - base_addr;
        const end_off = std.math.add(usize, aligned_off, len) catch return error.OutOfMemory;
        if (end_off > self.buf.len) return error.OutOfMemory;
        self.offset = end_off;
        if (end_off > self.high_water) self.high_water = end_off;
        return self.buf[aligned_off..end_off];
    }

    pub fn allocBytes(self: *FixedArena, len: usize, comptime alignment: usize) Error![]u8 {
        comptime std.debug.assert(std.math.isPowerOfTwo(alignment));
        return self.allocBytesAligned(len, alignment);
    }

    noinline fn listGrowBytes(
        self: *FixedArena,
        cur_ptr: ?[*]const u8,
        cur_len: usize,
        cap: *usize,
        elem_size: usize,
        elem_align: usize,
        min_need: usize,
    ) Error![*]u8 {
        var new_cap: usize = if (cap.* == 0) 8 else cap.* * 2;
        while (new_cap < min_need) {
            new_cap = std.math.mul(usize, new_cap, 2) catch return error.OutOfMemory;
        }
        const new_bytes_len = std.math.mul(usize, new_cap, elem_size) catch return error.OutOfMemory;
        const new_slice = try self.allocBytesAligned(new_bytes_len, elem_align);
        if (cur_len > 0) {
            const old_bytes_len = cur_len * elem_size;
            @memcpy(new_slice[0..old_bytes_len], cur_ptr.?[0..old_bytes_len]);
        }
        cap.* = new_cap;
        return new_slice.ptr;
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
                const len = self.items.len;
                var full: [*]T = self.items.ptr;
                if (len == self.cap) {
                    const raw = try arena.listGrowBytes(@ptrCast(full), len, &self.cap, @sizeOf(T), @alignOf(T), len + 1);
                    full = @ptrCast(@alignCast(raw));
                }
                full[len] = item;
                self.items = full[0 .. len + 1];
            }

            pub fn appendSlice(self: *Self, arena: *FixedArena, slice: []const T) Error!void {
                if (slice.len == 0) return;
                const len = self.items.len;
                const need = len + slice.len;
                var full: [*]T = self.items.ptr;
                if (need > self.cap) {
                    const raw = try arena.listGrowBytes(@ptrCast(full), len, &self.cap, @sizeOf(T), @alignOf(T), need);
                    full = @ptrCast(@alignCast(raw));
                }
                @memcpy(full[len..need], slice);
                self.items = full[0..need];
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
