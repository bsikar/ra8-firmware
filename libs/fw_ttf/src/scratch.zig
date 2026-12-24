//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Double-ended bounded bump scratch allocator for zero-heap freestanding glyph
//! decoding and scanline rasterization.
//!
//! Persistent per-glyph outputs (decoded vertices, flattened edges) grow upward
//! from `front`; scoped temporaries (raw glyph points, scanline accumulators,
//! active edge lists) grow downward from `back` and are released immediately
//! via `saveBack` / `restoreBack`.

const std = @import("std");
const reader = @import("reader.zig");

pub const Error = reader.Error;

/// Caller-backed bounded double-ended scratch buffer.
pub const Scratch = struct {
    buf: []u8,
    front: usize = 0,
    back: usize,
    high_water: usize = 0,

    pub fn init(buf: []u8) Scratch {
        return .{
            .buf = buf,
            .front = 0,
            .back = buf.len,
            .high_water = 0,
        };
    }

    /// Reset both ends to empty while preserving `high_water` statistics.
    pub fn reset(self: *Scratch) void {
        self.front = 0;
        self.back = self.buf.len;
    }

    pub inline fn saveFront(self: Scratch) usize {
        return self.front;
    }

    pub inline fn restoreFront(self: *Scratch, mark: usize) void {
        std.debug.assert(mark <= self.front);
        self.front = mark;
    }

    pub inline fn saveBack(self: Scratch) usize {
        return self.back;
    }

    pub inline fn restoreBack(self: *Scratch, mark: usize) void {
        std.debug.assert(mark >= self.back and mark <= self.buf.len);
        self.back = mark;
    }

    pub inline fn usedBytes(self: Scratch) usize {
        return self.front + (self.buf.len - self.back);
    }

    pub inline fn remainingBytes(self: Scratch) usize {
        return self.back - self.front;
    }

    pub inline fn highWaterBytes(self: Scratch) usize {
        return self.high_water;
    }

    inline fn recordHighWater(self: *Scratch) void {
        const used = self.usedBytes();
        if (used > self.high_water) self.high_water = used;
    }

    /// Align `front` up to `@alignOf(T)` and return the aligned start offset.
    pub fn alignFront(self: *Scratch, comptime T: type) Error!usize {
        const alignment = @alignOf(T);
        const base_addr = @intFromPtr(self.buf.ptr);
        const cur_addr = std.math.add(usize, base_addr, self.front) catch return error.ScratchExhausted;
        const aligned_addr = std.mem.alignForward(usize, cur_addr, alignment);
        const next_front = aligned_addr - base_addr;
        if (next_front > self.back) return error.ScratchExhausted;
        self.front = next_front;
        self.recordHighWater();
        return next_front;
    }

    /// Allocate `count` uninitialized elements of `T` from the front end.
    pub fn allocFront(self: *Scratch, comptime T: type, count: usize) Error![]T {
        const start = try self.alignFront(T);
        if (count == 0) return &.{};
        const byte_len = std.math.mul(usize, count, @sizeOf(T)) catch return error.ScratchExhausted;
        const end = std.math.add(usize, start, byte_len) catch return error.ScratchExhausted;
        if (end > self.back) return error.ScratchExhausted;
        self.front = end;
        self.recordHighWater();
        const ptr: [*]T = @ptrCast(@alignCast(self.buf[start..end].ptr));
        return ptr[0..count];
    }

    /// Allocate `count` zero-initialized elements of `T` from the back end.
    pub fn allocBackZeroed(self: *Scratch, comptime T: type, count: usize) Error![]T {
        const slice = try self.allocBack(T, count);
        @memset(std.mem.sliceAsBytes(slice), 0);
        return slice;
    }

    /// Allocate `count` uninitialized elements of `T` from the back end.
    pub fn allocBack(self: *Scratch, comptime T: type, count: usize) Error![]T {
        if (count == 0) return &.{};
        const byte_len = std.math.mul(usize, count, @sizeOf(T)) catch return error.ScratchExhausted;
        if (byte_len > self.back) return error.ScratchExhausted;
        const raw_start = self.back - byte_len;
        const alignment = @alignOf(T);
        const base_addr = @intFromPtr(self.buf.ptr);
        const raw_addr = std.math.add(usize, base_addr, raw_start) catch return error.ScratchExhausted;
        const aligned_addr = std.mem.alignBackward(usize, raw_addr, alignment);
        if (aligned_addr < base_addr) return error.ScratchExhausted;
        const start = aligned_addr - base_addr;
        if (start < self.front) return error.ScratchExhausted;
        self.back = start;
        self.recordHighWater();
        const ptr: [*]T = @ptrCast(@alignCast(self.buf[start .. start + byte_len].ptr));
        return ptr[0..count];
    }

    /// Contiguous growable list backed directly by the front of a `Scratch`.
    /// Must be the sole front consumer while active.
    pub fn FrontList(comptime T: type) type {
        return struct {
            const Self = @This();

            scratch: *Scratch,
            start_offset: usize,
            len: usize = 0,

            pub fn init(scratch: *Scratch) Error!Self {
                const start = try scratch.alignFront(T);
                return .{
                    .scratch = scratch,
                    .start_offset = start,
                    .len = 0,
                };
            }

            pub fn append(self: *Self, value: T) Error!void {
                const expected_front = self.start_offset + self.len * @sizeOf(T);
                std.debug.assert(self.scratch.front == expected_front);
                const next_front = std.math.add(usize, expected_front, @sizeOf(T)) catch return error.ScratchExhausted;
                if (next_front > self.scratch.back) return error.ScratchExhausted;
                const slot: *T = @ptrCast(@alignCast(self.scratch.buf[expected_front..next_front].ptr));
                slot.* = value;
                self.scratch.front = next_front;
                self.len += 1;
                self.scratch.recordHighWater();
            }

            pub fn items(self: Self) []T {
                if (self.len == 0) return &.{};
                const end = self.start_offset + self.len * @sizeOf(T);
                const ptr: [*]T = @ptrCast(@alignCast(self.scratch.buf[self.start_offset..end].ptr));
                return ptr[0..self.len];
            }

            pub fn constItems(self: Self) []const T {
                return self.items();
            }
        };
    }
};

test "Scratch allocates front and back without overlap, tracks high-water, and restores" {
    var storage: [64]u8 align(8) = undefined;
    var s = Scratch.init(&storage);

    const a = try s.allocFront(u32, 4);
    try std.testing.expectEqual(@as(usize, 4), a.len);
    const back_mark = s.saveBack();
    const b = try s.allocBack(u32, 4);
    try std.testing.expectEqual(@as(usize, 4), b.len);
    try std.testing.expect(@intFromPtr(a.ptr + a.len) <= @intFromPtr(b.ptr));
    try std.testing.expect(s.high_water >= 32);

    // Exhausting remaining gap fails cleanly without corrupting state.
    try std.testing.expectError(error.ScratchExhausted, s.allocFront(u32, 16));
    s.restoreBack(back_mark);
    try std.testing.expectEqual(storage.len, s.back);
    const high_before_reset = s.high_water;
    s.reset();
    try std.testing.expectEqual(@as(usize, 0), s.front);
    try std.testing.expectEqual(storage.len, s.back);
    try std.testing.expectEqual(high_before_reset, s.high_water);
}

test "Scratch.FrontList appends aligned items until scratch exhaustion" {
    var storage: [24]u8 align(8) = undefined;
    var s = Scratch.init(&storage);
    var list = try Scratch.FrontList(u32).init(&s);
    for (0..6) |i| try list.append(@intCast(i * 10));
    try std.testing.expectError(error.ScratchExhausted, list.append(60));
    try std.testing.expectEqual(@as(usize, 6), list.constItems().len);
    try std.testing.expectEqual(@as(u32, 50), list.constItems()[5]);
}
