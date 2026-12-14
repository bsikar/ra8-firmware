//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The libwebp-shaped face of the shared decoder scratch contract, using
//! `ra8_imgdec.scratch` directly via Zig `@import`.

const imgdec = @import("ra8_imgdec");
const core_err = @import("ra8_core").err;
pub const Scratch = imgdec.Scratch;

var s_arena: ?*Scratch = null;

pub export fn ra8_webp_arena_bind(arena: ?*Scratch) callconv(.c) void {
    s_arena = arena;
    const slot = arena orelse return;
    if (imgdec.scratch.init(slot, if (slot.base) |b| b[0..slot.cap] else &.{}) != core_err.k_ra8_ok) {
        imgdec.scratch.reset(slot);
    }
}

pub export fn ra8_webp_arena_unbind() callconv(.c) void {
    s_arena = null;
}

pub export fn ra8_webp_arena_malloc(n: usize) callconv(.c) ?*anyopaque {
    const slot = s_arena orelse return null;
    return @ptrCast(imgdec.scratch.alloc(slot, n));
}

pub export fn ra8_webp_arena_calloc(nmemb: usize, size: usize) callconv(.c) ?*anyopaque {
    const slot = s_arena orelse return null;
    return @ptrCast(imgdec.scratch.calloc(slot, nmemb, size));
}

pub export fn ra8_webp_arena_free(p: ?*anyopaque) callconv(.c) void {
    const slot = s_arena orelse return;
    const block: ?[*]u8 = if (p) |raw| @ptrCast(raw) else null;
    imgdec.scratch.free(slot, block);
}
