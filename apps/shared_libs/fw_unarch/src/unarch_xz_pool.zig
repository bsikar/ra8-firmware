//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap allocation pool for vendored xz-embedded (RA8FW-1202), using
//! `fw_imgdec.scratch` directly via Zig `@import`.
const std = @import("std");

const core_err = @import("fw_core").err;
const imgdec = @import("fw_imgdec");

const Scratch = imgdec.Scratch;

const k_ra8_ok = core_err.k_ra8_ok;
const k_ra8_err_invalid_size = core_err.k_ra8_err_invalid_size;
const k_ra8_err_busy = core_err.k_ra8_err_busy;
const k_ra8_err_null_ptr = core_err.k_ra8_err_null_ptr;

const pool_align: usize = imgdec.scratch.Limits.alignment;

var s_pool: Scratch = .{};

pub export fn unarch_xz_pool_install(base: ?*anyopaque, len: usize) callconv(.c) u16 {
    const ptr = base orelse return k_ra8_err_null_ptr;
    if (len == 0) return k_ra8_err_invalid_size;
    if (@intFromPtr(ptr) % pool_align != 0) return k_ra8_err_invalid_size;
    if (len > std.math.maxInt(u32)) return @import("fw_core").err.k_ra8_err_invalid_arg;
    if (s_pool.base != null) return k_ra8_err_busy;
    const raw: [*]u8 = @ptrCast(ptr);
    return imgdec.scratch.init(&s_pool, raw[0..len]);
}

pub export fn unarch_xz_pool_reset() callconv(.c) void {
    imgdec.scratch.reset(&s_pool);
    s_pool.base = null;
    s_pool.cap = 0;
}

pub export fn unarch_xz_pool_alloc(size: u32) callconv(.c) ?*anyopaque {
    return @ptrCast(imgdec.scratch.alloc(&s_pool, size));
}

pub export fn unarch_xz_pool_used() callconv(.c) u32 {
    return @intCast(s_pool.offset);
}
