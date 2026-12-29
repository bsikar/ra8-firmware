// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Shared in-memory block device fixture and LE helpers for `tests/storage/tests/*`.

const std = @import("std");

pub const default_block_size: u32 = 512;
pub const reads_inf: u32 = std.math.maxInt(u32);

pub const MemDisk = struct {
    bytes: []u8 = &.{},
    block_count: u32 = 0,
    byte_count: u32 = 0,

    pub fn free(self: *MemDisk) void {
        if (self.bytes.len > 0) {
            std.testing.allocator.free(self.bytes);
            self.bytes = &.{};
        }
        self.block_count = 0;
        self.byte_count = 0;
    }

    pub fn alloc(self: *MemDisk, blocks: u32, block_size: u32) ![]u8 {
        self.free();
        const byte_count: u32 = blocks * block_size;
        const buf = try std.testing.allocator.alloc(u8, byte_count);
        @memset(buf, 0);
        self.bytes = buf;
        self.block_count = blocks;
        self.byte_count = byte_count;
        return buf;
    }
};

pub const InjectDisk = struct {
    bytes: []u8 = &.{},
    block_count: u32 = 0,
    byte_count: u32 = 0,
    reads_left: u32 = 0,
    fail_read_lba: ?u64 = null,
    fail_write_lba: ?u64 = null,
    writes_fail: u8 = 0,
};

pub fn put16(p: []u8, off: usize, v: u16) void {
    std.mem.writeInt(u16, p[off..][0..2], v, .little);
}

pub fn put32(p: []u8, off: usize, v: u32) void {
    std.mem.writeInt(u32, p[off..][0..4], v, .little);
}

pub fn forC(comptime C: type, comptime block_size: u32) type {
    return struct {
        pub const Disk = MemDisk;
        pub const FaultDisk = InjectDisk;

        pub fn read(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) C.Ra8Err {
            const d: *const MemDisk = @ptrCast(@alignCast(ctx orelse return C.invalid_arg));
            if (count > d.block_count or lba > d.block_count - count) return C.out_of_range;
            const n: usize = @as(usize, count) * block_size;
            const off: usize = @as(usize, @intCast(lba)) * block_size;
            @memcpy((buf orelse return C.null_ptr)[0..n], d.bytes[off..][0..n]);
            return C.ok;
        }

        pub fn write(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) C.Ra8Err {
            const d: *MemDisk = @ptrCast(@alignCast(ctx orelse return C.invalid_arg));
            if (count > d.block_count or lba > d.block_count - count) return C.out_of_range;
            const n: usize = @as(usize, count) * block_size;
            const off: usize = @as(usize, @intCast(lba)) * block_size;
            @memcpy(d.bytes[off..][0..n], (buf orelse return C.null_ptr)[0..n]);
            return C.ok;
        }

        pub fn capacity(ctx: ?*anyopaque, block_count: ?*u64, out_block_size: ?*u32) C.Ra8Err {
            const d: *const MemDisk = @ptrCast(@alignCast(ctx orelse return C.invalid_arg));
            (block_count orelse return C.null_ptr).* = d.block_count;
            (out_block_size orelse return C.null_ptr).* = block_size;
            return C.ok;
        }

        pub fn backend(disk: *MemDisk) C.Ra8FsBackend {
            return .{
                .read_block = @ptrCast(&read),
                .write_block = @ptrCast(&write),
                .get_capacity = @ptrCast(&capacity),
                .ctx = disk,
            };
        }

        pub fn injRead(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]u8) C.Ra8Err {
            const d: *InjectDisk = @ptrCast(@alignCast(ctx orelse return C.invalid_arg));
            if (d.fail_read_lba) |target| {
                if (lba == target) return C.hw_error;
            }
            if (d.reads_left == 0) return C.hw_error;
            if (d.reads_left != reads_inf) d.reads_left -= 1;
            if (count > d.block_count or lba > d.block_count - count) return C.out_of_range;
            const n: usize = @as(usize, count) * block_size;
            const off: usize = @as(usize, @intCast(lba)) * block_size;
            @memcpy((buf orelse return C.null_ptr)[0..n], d.bytes[off..][0..n]);
            return C.ok;
        }

        pub fn injWrite(ctx: ?*anyopaque, lba: u64, count: u32, buf: ?[*]const u8) C.Ra8Err {
            const d: *InjectDisk = @ptrCast(@alignCast(ctx orelse return C.invalid_arg));
            if (d.writes_fail != 0) return C.hw_error;
            if (d.fail_write_lba) |target| {
                if (lba == target) return C.hw_error;
            }
            if (count > d.block_count or lba > d.block_count - count) return C.out_of_range;
            const n: usize = @as(usize, count) * block_size;
            const off: usize = @as(usize, @intCast(lba)) * block_size;
            @memcpy(d.bytes[off..][0..n], (buf orelse return C.null_ptr)[0..n]);
            return C.ok;
        }

        pub fn injCapacity(ctx: ?*anyopaque, block_count: ?*u64, out_block_size: ?*u32) C.Ra8Err {
            const d: *const InjectDisk = @ptrCast(@alignCast(ctx orelse return C.invalid_arg));
            (block_count orelse return C.null_ptr).* = d.block_count;
            (out_block_size orelse return C.null_ptr).* = block_size;
            return C.ok;
        }

        pub fn injBackend(disk: *InjectDisk) C.Ra8FsBackend {
            return .{
                .read_block = @ptrCast(&injRead),
                .write_block = @ptrCast(&injWrite),
                .get_capacity = @ptrCast(&injCapacity),
                .ctx = disk,
            };
        }
    };
}
