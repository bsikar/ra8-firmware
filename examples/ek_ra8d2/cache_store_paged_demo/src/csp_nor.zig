//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RAM-backed native NOR flash driver for `cache_store_paged_demo`.

const std = @import("std");
const wl = @import("ra8_wear_level");
const wl_nor = @import("ra8_wear_level_nor");

pub const csp_nor_blocks: u32 = 64;
pub const csp_nor_block_bytes: u32 = 2048;
pub const csp_nor_total_bytes: usize = @as(usize, csp_nor_blocks) * @as(usize, csp_nor_block_bytes);

var nor_backing: [csp_nor_total_bytes]u8 = undefined;

fn norRead(_: ?*anyopaque, byte_offset: u64, dst: []u8) wl.Error!void {
    const start = std.math.cast(usize, byte_offset) orelse return wl.Error.OutOfRange;
    const end = std.math.add(usize, start, dst.len) catch return wl.Error.OutOfRange;
    if (end > nor_backing.len) return wl.Error.OutOfRange;
    @memcpy(dst, nor_backing[start..end]);
}

fn norProgram(_: ?*anyopaque, byte_offset: u64, src: []const u8) wl.Error!void {
    const start = std.math.cast(usize, byte_offset) orelse return wl.Error.OutOfRange;
    const end = std.math.add(usize, start, src.len) catch return wl.Error.OutOfRange;
    if (end > nor_backing.len) return wl.Error.OutOfRange;
    for (nor_backing[start..end], src) |*b, s| b.* &= s;
}

fn norBlockErase(_: ?*anyopaque, block: u32) wl.Error!void {
    if (block >= csp_nor_blocks) return wl.Error.OutOfRange;
    const base: usize = @as(usize, block) * @as(usize, csp_nor_block_bytes);
    @memset(nor_backing[base .. base + csp_nor_block_bytes], 0xFF);
}

fn norBlockErasedVerify(_: ?*anyopaque, block: u32) wl.Error!bool {
    if (block >= csp_nor_blocks) return wl.Error.OutOfRange;
    const base: usize = @as(usize, block) * @as(usize, csp_nor_block_bytes);
    for (nor_backing[base .. base + csp_nor_block_bytes]) |b| {
        if (b != 0xFF) return false;
    }
    return true;
}

pub fn init() wl.Error!wl_nor.DriverGeometry {
    return .{
        .driver = .{
            .ctx = null,
            .readFn = norRead,
            .programFn = norProgram,
            .eraseBlockFn = norBlockErase,
            .verifyErasedFn = norBlockErasedVerify,
        },
        .total_blocks = csp_nor_blocks,
        .block_size = csp_nor_block_bytes,
        .verify_erased = true,
    };
}

pub fn wipe() void {
    @memset(&nor_backing, 0xFF);
}
