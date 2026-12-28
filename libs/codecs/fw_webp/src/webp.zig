//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `libs/codecs/fw_webp` over `libfw_webp.a` singletons.

const imgdec = @import("fw_imgdec");
const core = @import("core/root.zig");

pub const Scratch = imgdec.Scratch;
pub const bytes_per_px: u32 = 4;
const max_dim: u32 = 8192;

const ok: u16 = 0;
const err_invalid_arg: u16 = 0x103;
const err_not_supported: u16 = 0x107;
const err_validation_failed: u16 = 0x501;
const err_null_ptr: u16 = 0x504;

extern fn ra8_webp_arena_bind(arena: ?*Scratch) callconv(.c) void;
extern fn ra8_webp_arena_unbind() callconv(.c) void;
extern fn ra8_webp_arena_malloc(n: usize) callconv(.c) ?*anyopaque;
extern fn ra8_webp_arena_calloc(nmemb: usize, size: usize) callconv(.c) ?*anyopaque;
extern fn ra8_webp_arena_free(p: ?*anyopaque) callconv(.c) void;
extern fn fw_webp_decode_rgba(
    data: ?[*]const u8,
    size: usize,
    arena_ptr: ?*Scratch,
    out_rgba: ?[*]u8,
    out_stride: usize,
    out_capacity: usize,
    out_w: ?*u32,
    out_h: ?*u32,
) callconv(.c) u16;
extern fn fw_webp_imgdec_bind(out: ?*imgdec.Handle, scratch: ?*Scratch) callconv(.c) u16;

pub fn arenaBind(arena: ?*Scratch) void {
    ra8_webp_arena_bind(arena);
}
pub fn arenaUnbind() void {
    ra8_webp_arena_unbind();
}
pub fn arenaMalloc(n: usize) ?*anyopaque {
    return ra8_webp_arena_malloc(n);
}
pub fn arenaCalloc(nmemb: usize, size: usize) ?*anyopaque {
    return ra8_webp_arena_calloc(nmemb, size);
}
pub fn arenaFree(p: ?*anyopaque) void {
    ra8_webp_arena_free(p);
}
pub fn getInfo(data: []const u8, out_w: *u32, out_h: *u32) u16 {
    if (data.len == 0) return err_invalid_arg;
    const info = core.probeWithLimit(data, max_dim) catch |err| switch (err) {
        error.DimensionTooLarge => return err_not_supported,
        else => return err_validation_failed,
    };
    out_w.* = info.width;
    out_h.* = info.height;
    return ok;
}
pub fn decodeRgba(data: []const u8, arena_ptr: *Scratch, out_rgba: []u8, out_stride: usize, out_w: *u32, out_h: *u32) u16 {
    return fw_webp_decode_rgba(data.ptr, data.len, arena_ptr, out_rgba.ptr, out_stride, out_rgba.len, out_w, out_h);
}
pub fn imgdecBind(out: *imgdec.Handle, scratch: *Scratch) u16 {
    return fw_webp_imgdec_bind(out, scratch);
}

pub const abi = struct {
    pub fn fw_webp_get_info(data: ?[*]const u8, size: usize, out_w: ?*u32, out_h: ?*u32) u16 {
        const src = data orelse return err_null_ptr;
        const w_out = out_w orelse return err_null_ptr;
        const h_out = out_h orelse return err_null_ptr;
        return getInfo(src[0..size], w_out, h_out);
    }
    pub fn fw_webp_decode_rgba(data: ?[*]const u8, size: usize, arena_ptr: ?*Scratch, out_rgba: ?[*]u8, out_stride: usize, out_capacity: usize, out_w: ?*u32, out_h: ?*u32) u16 {
        return decodeRgbaRaw(data, size, arena_ptr, out_rgba, out_stride, out_capacity, out_w, out_h);
    }
    pub fn webpImgdecBind(out: anytype, scratch: anytype) u16 {
        return fw_webp_imgdec_bind(@ptrCast(out), @ptrCast(scratch));
    }
};

fn decodeRgbaRaw(data: ?[*]const u8, size: usize, arena_ptr: ?*Scratch, out_rgba: ?[*]u8, out_stride: usize, out_capacity: usize, out_w: ?*u32, out_h: ?*u32) u16 {
    return fw_webp_decode_rgba(data, size, arena_ptr, out_rgba, out_stride, out_capacity, out_w, out_h);
}
