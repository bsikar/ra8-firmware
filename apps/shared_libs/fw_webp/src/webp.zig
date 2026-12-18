//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `apps/shared_libs/fw_webp` over `libfw_webp.a` singletons.

const imgdec = @import("fw_imgdec");

pub const Scratch = imgdec.Scratch;
pub const bytes_per_px: u32 = 4;

extern fn ra8_webp_arena_bind(arena: ?*Scratch) callconv(.c) void;
extern fn ra8_webp_arena_unbind() callconv(.c) void;
extern fn ra8_webp_arena_malloc(n: usize) callconv(.c) ?*anyopaque;
extern fn ra8_webp_arena_calloc(nmemb: usize, size: usize) callconv(.c) ?*anyopaque;
extern fn ra8_webp_arena_free(p: ?*anyopaque) callconv(.c) void;
extern fn fw_webp_get_info(data: ?[*]const u8, size: usize, out_w: ?*u32, out_h: ?*u32) callconv(.c) u16;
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
    return fw_webp_get_info(data.ptr, data.len, out_w, out_h);
}
pub fn decodeRgba(data: []const u8, arena_ptr: *Scratch, out_rgba: []u8, out_stride: usize, out_w: *u32, out_h: *u32) u16 {
    return fw_webp_decode_rgba(data.ptr, data.len, arena_ptr, out_rgba.ptr, out_stride, out_rgba.len, out_w, out_h);
}
pub fn imgdecBind(out: *imgdec.Handle, scratch: *Scratch) u16 {
    return fw_webp_imgdec_bind(out, scratch);
}

pub const abi = struct {
    pub extern fn fw_webp_get_info(data: ?[*]const u8, size: usize, out_w: ?*u32, out_h: ?*u32) callconv(.c) u16;
    pub extern fn fw_webp_decode_rgba(data: ?[*]const u8, size: usize, arena_ptr: ?*Scratch, out_rgba: ?[*]u8, out_stride: usize, out_capacity: usize, out_w: ?*u32, out_h: ?*u32) callconv(.c) u16;
    pub fn webpImgdecBind(out: anytype, scratch: anytype) u16 {
        return fw_webp_imgdec_bind(@ptrCast(out), @ptrCast(scratch));
    }
};
