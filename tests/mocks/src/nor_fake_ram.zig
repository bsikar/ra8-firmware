// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! RAM-backed native NOR flash driver (`ra8_wear_level.NorDriver`) for host tests.

const std = @import("std");
const wl = @import("ra8_wear_level");
const wl_nor = @import("ra8_wear_level_nor");

pub const total_blocks: u32 = 64;
pub const block_bytes: u32 = 4096;
const total_bytes: usize = @as(usize, total_blocks) * @as(usize, block_bytes);

var s_fake_backing: [total_bytes]u8 = @splat(0xFF);
var s_fake_fail_writes: u32 = 0;

fn internalRead(_: ?*anyopaque, byte_offset: u64, dst: []u8) wl.Error!void {
    const start = std.math.cast(usize, byte_offset) orelse return wl.Error.OutOfRange;
    const end = std.math.add(usize, start, dst.len) catch return wl.Error.OutOfRange;
    if (end > s_fake_backing.len) return wl.Error.OutOfRange;
    @memcpy(dst, s_fake_backing[start..end]);
}

fn internalProgram(_: ?*anyopaque, byte_offset: u64, src: []const u8) wl.Error!void {
    if (s_fake_fail_writes != 0) {
        s_fake_fail_writes -= 1;
        return wl.Error.DriverError;
    }
    const start = std.math.cast(usize, byte_offset) orelse return wl.Error.OutOfRange;
    const end = std.math.add(usize, start, src.len) catch return wl.Error.OutOfRange;
    if (end > s_fake_backing.len) return wl.Error.OutOfRange;
    for (s_fake_backing[start..end], src) |*b, s| b.* &= s;
}

fn internalBlockErase(_: ?*anyopaque, block: u32) wl.Error!void {
    if (block >= total_blocks) return wl.Error.OutOfRange;
    const base: usize = @as(usize, block) * @as(usize, block_bytes);
    @memset(s_fake_backing[base .. base + block_bytes], 0xFF);
}

fn internalBlockErasedVerify(_: ?*anyopaque, block: u32) wl.Error!bool {
    if (block >= total_blocks) return wl.Error.OutOfRange;
    const base: usize = @as(usize, block) * @as(usize, block_bytes);
    for (s_fake_backing[base .. base + block_bytes]) |b| {
        if (b != 0xFF) return false;
    }
    return true;
}

pub fn init() wl.Error!wl_nor.DriverGeometry {
    return .{
        .driver = .{
            .ctx = null,
            .readFn = internalRead,
            .programFn = internalProgram,
            .eraseBlockFn = internalBlockErase,
            .verifyErasedFn = internalBlockErasedVerify,
        },
        .total_blocks = total_blocks,
        .block_size = block_bytes,
        .verify_erased = true,
    };
}

pub fn wipe() void {
    s_fake_fail_writes = 0;
    @memset(&s_fake_backing, 0xFF);
}

pub fn failWrites(count: u32) void {
    s_fake_fail_writes = count;
}
