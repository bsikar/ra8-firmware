//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Bounded bump scratch arena over a caller-supplied byte slice.
//! Zero heap allocation; supports scoped checkpoints and peak usage tracking.

const std = @import("std");

pub const Error = error{
    ScratchExhausted,
};

pub const ScratchArena = struct {
    buf: []u8,
    offset: usize = 0,
    high_water: usize = 0,

    pub const Mark = usize;

    pub fn init(buf: []u8) ScratchArena {
        return .{ .buf = buf, .offset = 0, .high_water = 0 };
    }

    pub fn reset(self: *ScratchArena) void {
        self.offset = 0;
    }

    pub fn mark(self: *const ScratchArena) Mark {
        return self.offset;
    }

    pub fn rewind(self: *ScratchArena, saved: Mark) void {
        if (saved <= self.offset) {
            self.offset = saved;
        }
    }

    pub fn remaining(self: *const ScratchArena) usize {
        return self.buf.len - self.offset;
    }

    pub fn allocBytes(self: *ScratchArena, len: usize, alignment: usize) Error![]u8 {
        const align_mask = if (alignment <= 1) 0 else alignment - 1;
        const base_addr = @intFromPtr(self.buf.ptr);
        const cur_addr = base_addr + self.offset;
        const aligned_addr = (cur_addr + align_mask) & ~align_mask;
        const start = aligned_addr - base_addr;
        const end = std.math.add(usize, start, len) catch return error.ScratchExhausted;
        if (end > self.buf.len) return error.ScratchExhausted;
        self.offset = end;
        if (end > self.high_water) self.high_water = end;
        return self.buf[start..end];
    }

    pub fn alloc(self: *ScratchArena, comptime T: type, count: usize) Error![]T {
        const byte_len = std.math.mul(usize, count, @sizeOf(T)) catch return error.ScratchExhausted;
        const raw = try self.allocBytes(byte_len, @alignOf(T));
        const ptr: [*]T = @ptrCast(@alignCast(raw.ptr));
        return ptr[0..count];
    }

    pub fn allocZeroed(self: *ScratchArena, comptime T: type, count: usize) Error![]T {
        const slice = try self.alloc(T, count);
        @memset(std.mem.sliceAsBytes(slice), 0);
        return slice;
    }

    pub fn create(self: *ScratchArena, comptime T: type) Error!*T {
        const slice = try self.alloc(T, 1);
        return &slice[0];
    }
};
