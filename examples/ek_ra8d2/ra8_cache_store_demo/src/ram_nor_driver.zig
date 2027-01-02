//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RAM-backed native NOR flash driver for `ra8_cache_store_demo`.

const std = @import("std");
const wl = @import("ra8_wear_level");
const wl_nor = @import("ra8_wear_level_nor");

pub const total_blocks: u32 = 64;
pub const block_bytes: u32 = 2048;
pub const total_bytes: usize = @as(usize, total_blocks) * @as(usize, block_bytes);

var ram_backing: [total_bytes]u8 = undefined;

fn ramRead(_: ?*anyopaque, byte_offset: u64, dst: []u8) wl.Error!void {
    const start = std.math.cast(usize, byte_offset) orelse return wl.Error.OutOfRange;
    const end = std.math.add(usize, start, dst.len) catch return wl.Error.OutOfRange;
    if (end > ram_backing.len) return wl.Error.OutOfRange;
    @memcpy(dst, ram_backing[start..end]);
}

fn ramProgram(_: ?*anyopaque, byte_offset: u64, src: []const u8) wl.Error!void {
    const start = std.math.cast(usize, byte_offset) orelse return wl.Error.OutOfRange;
    const end = std.math.add(usize, start, src.len) catch return wl.Error.OutOfRange;
    if (end > ram_backing.len) return wl.Error.OutOfRange;
    for (ram_backing[start..end], src) |*b, s| b.* &= s;
}

fn ramBlockErase(_: ?*anyopaque, block: u32) wl.Error!void {
    if (block >= total_blocks) return wl.Error.OutOfRange;
    const base: usize = @as(usize, block) * @as(usize, block_bytes);
    @memset(ram_backing[base .. base + block_bytes], 0xFF);
}

fn ramBlockErasedVerify(_: ?*anyopaque, block: u32) wl.Error!bool {
    if (block >= total_blocks) return wl.Error.OutOfRange;
    const base: usize = @as(usize, block) * @as(usize, block_bytes);
    for (ram_backing[base .. base + block_bytes]) |b| {
        if (b != 0xFF) return false;
    }
    return true;
}

pub fn init() wl.Error!wl_nor.DriverGeometry {
    return .{
        .driver = .{
            .ctx = null,
            .readFn = ramRead,
            .programFn = ramProgram,
            .eraseBlockFn = ramBlockErase,
            .verifyErasedFn = ramBlockErasedVerify,
        },
        .total_blocks = total_blocks,
        .block_size = block_bytes,
        .verify_erased = true,
    };
}

pub fn wipe() void {
    @memset(&ram_backing, 0xFF);
}
