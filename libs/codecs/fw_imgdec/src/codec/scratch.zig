//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded bump-allocator scratch arena (`ScratchArena`) with mark/rewind
//! checkpoints and high-water tracking. Zero heap allocation; suitable for
//! freestanding embedded targets.

const types = @import("types.zig");
const DecodeError = types.DecodeError;
const Limits = types.Limits;

/// Caller-backed bounded bump arena with checkpoint rewind.
pub const ScratchArena = struct {
    buf: []u8,
    offset: usize = 0,
    high_water: usize = 0,

    /// Saved arena cursor for scoped allocations.
    pub const Mark = struct {
        offset: usize,
    };

    /// Wrap a caller-owned byte buffer as a bounded scratch arena.
    pub fn init(buf: []u8) ScratchArena {
        return .{ .buf = buf };
    }

    /// Reset cursor to zero while preserving `high_water`.
    pub fn reset(self: *ScratchArena) void {
        self.offset = 0;
    }

    /// Capture the current cursor so temporary allocations can be reclaimed.
    pub fn mark(self: *const ScratchArena) Mark {
        return .{ .offset = self.offset };
    }

    /// Rewind the cursor back to a previously captured `Mark`.
    pub fn rewind(self: *ScratchArena, m: Mark) void {
        if (m.offset <= self.offset) {
            self.offset = m.offset;
        }
    }

    /// Remaining raw bytes before alignment padding.
    pub fn remaining(self: *const ScratchArena) usize {
        return self.buf.len -| self.offset;
    }

    /// Peak byte occupancy reached since `init`.
    pub fn highWater(self: *const ScratchArena) usize {
        return self.high_water;
    }

    /// Allocate `n` raw bytes aligned to `alignment` (must be power of two).
    pub fn allocBytes(self: *ScratchArena, n: usize, alignment: usize) DecodeError![]u8 {
        if (alignment == 0 or (alignment & (alignment - 1)) != 0) {
            return error.InvalidArgument;
        }
        if (n == 0) {
            return self.buf[self.offset..self.offset];
        }

        const base_addr = @intFromPtr(self.buf.ptr);
        const cur_addr = addChecked(base_addr, self.offset) orelse return error.OutOfScratch;
        const mask = alignment - 1;
        const rounded = addChecked(cur_addr, mask) orelse return error.OutOfScratch;
        const aligned_addr = rounded & ~mask;
        if (aligned_addr < cur_addr) return error.OutOfScratch;

        const pad = aligned_addr - cur_addr;
        const start = addChecked(self.offset, pad) orelse return error.OutOfScratch;
        const end = addChecked(start, n) orelse return error.OutOfScratch;
        if (end > self.buf.len) return error.OutOfScratch;

        self.offset = end;
        if (end > self.high_water) self.high_water = end;
        return self.buf[start..end];
    }

    /// Allocate a slice of `count` elements of type `T`.
    pub fn alloc(self: *ScratchArena, comptime T: type, count: usize) DecodeError![]T {
        const align_req = @max(@alignOf(T), @as(usize, 1));
        const byte_len = mulChecked(count, @sizeOf(T)) orelse return error.OutOfScratch;
        const raw = try self.allocBytes(byte_len, align_req);
        if (count == 0) return &.{};
        const aligned_ptr: [*]align(@alignOf(T)) u8 = @alignCast(raw.ptr);
        const typed_ptr: [*]T = @ptrCast(aligned_ptr);
        return typed_ptr[0..count];
    }

    /// Allocate a slice of `count` elements of type `T` initialized to zero.
    pub fn allocZeroed(self: *ScratchArena, comptime T: type, count: usize) DecodeError![]T {
        const slice = try self.alloc(T, count);
        if (slice.len > 0) {
            const raw: [*]u8 = @ptrCast(slice.ptr);
            @memset(raw[0 .. slice.len * @sizeOf(T)], 0);
        }
        return slice;
    }

    /// Allocate a single `T` aligned to `Limits.scratch_align` or `@alignOf(T)`.
    pub fn create(self: *ScratchArena, comptime T: type) DecodeError!*T {
        const align_req = @max(@alignOf(T), Limits.scratch_align);
        const raw = try self.allocBytes(@sizeOf(T), align_req);
        const aligned_ptr: [*]align(@alignOf(T)) u8 = @alignCast(raw.ptr);
        return @ptrCast(aligned_ptr);
    }

    /// Allocate a single zero-initialized `T`.
    pub fn createZeroed(self: *ScratchArena, comptime T: type) DecodeError!*T {
        const ptr = try self.create(T);
        const raw: [*]u8 = @ptrCast(ptr);
        @memset(raw[0..@sizeOf(T)], 0);
        return ptr;
    }
};

fn addChecked(a: usize, b: usize) ?usize {
    const res = @addWithOverflow(a, b);
    return if (res[1] != 0) null else res[0];
}

fn mulChecked(a: usize, b: usize) ?usize {
    const res = @mulWithOverflow(a, b);
    return if (res[1] != 0) null else res[0];
}

const std = @import("std");

test "ScratchArena basic alloc, alignment, mark/rewind, and high_water" {
    var backing: [256]u8 align(16) = undefined;
    var arena = ScratchArena.init(&backing);

    try std.testing.expectEqual(@as(usize, 256), arena.remaining());
    try std.testing.expectEqual(@as(usize, 0), arena.highWater());

    const b1 = try arena.allocBytes(7, 1);
    try std.testing.expectEqual(@as(usize, 7), b1.len);

    const m = arena.mark();
    const u32s = try arena.alloc(u32, 4);
    try std.testing.expectEqual(@as(usize, 4), u32s.len);
    try std.testing.expectEqual(@as(usize, 0), @intFromPtr(u32s.ptr) % @alignOf(u32));

    const zeroed = try arena.allocZeroed(u16, 10);
    for (zeroed) |v| try std.testing.expectEqual(@as(u16, 0), v);

    const peak = arena.highWater();
    try std.testing.expect(peak >= 7 + 16 + 20);

    arena.rewind(m);
    try std.testing.expectEqual(@as(usize, 7), arena.offset);
    // High water survives rewind and reset.
    try std.testing.expectEqual(peak, arena.highWater());

    arena.reset();
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
    try std.testing.expectEqual(peak, arena.highWater());
}

test "ScratchArena rejects OOM, bad alignment, and multiplication overflow" {
    var backing: [32]u8 align(16) = undefined;
    var arena = ScratchArena.init(&backing);

    try std.testing.expectError(error.InvalidArgument, arena.allocBytes(4, 0));
    try std.testing.expectError(error.InvalidArgument, arena.allocBytes(4, 3));
    try std.testing.expectError(error.OutOfScratch, arena.allocBytes(33, 1));
    try std.testing.expectError(error.OutOfScratch, arena.alloc(u64, std.math.maxInt(usize) / 2));

    // Exact capacity succeeds, next 1 byte fails without mutating offset.
    _ = try arena.allocBytes(32, 16);
    try std.testing.expectEqual(@as(usize, 0), arena.remaining());
    try std.testing.expectError(error.OutOfScratch, arena.allocBytes(1, 1));

    // Zero-length alloc succeeds even when full.
    const empty = try arena.allocBytes(0, 1);
    try std.testing.expectEqual(@as(usize, 0), empty.len);
}

test "ScratchArena rejects extreme power-of-two alignment overflow without panicking" {
    var backing: [32]u8 align(16) = undefined;
    var arena = ScratchArena.init(&backing);
    const huge_align: usize = @as(usize, 1) << (@bitSizeOf(usize) - 1);
    try std.testing.expectError(error.OutOfScratch, arena.allocBytes(1, huge_align));
    try std.testing.expectEqual(@as(usize, 0), arena.offset);
}
