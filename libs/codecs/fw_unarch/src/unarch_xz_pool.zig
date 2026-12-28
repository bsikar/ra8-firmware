//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap scratch allocation pool for `fw_unarch` XZ decoding, backed
//! directly by `fw_imgdec.scratch`.

const std = @import("std");
const core_err = @import("fw_core").err;
const imgdec = @import("fw_imgdec");

const Scratch = imgdec.Scratch;
const pool_align: usize = imgdec.scratch.Limits.alignment;

var pool_state: Scratch = .{};

pub fn install(base: ?*anyopaque, len: usize) u16 {
    const ptr = base orelse return core_err.null_ptr;
    if (len == 0) return core_err.invalid_size;
    if (@intFromPtr(ptr) % pool_align != 0) return core_err.invalid_size;
    if (len > std.math.maxInt(u32)) return core_err.invalid_arg;
    if (pool_state.base != null) return core_err.busy;
    const raw: [*]u8 = @ptrCast(ptr);
    return imgdec.scratch.init(&pool_state, raw[0..len]);
}

pub fn reset() void {
    imgdec.scratch.reset(&pool_state);
    pool_state.base = null;
    pool_state.cap = 0;
}

pub fn alloc(size: u32) ?*anyopaque {
    return @ptrCast(imgdec.scratch.alloc(&pool_state, size));
}

pub fn used() u32 {
    return @intCast(pool_state.offset);
}
