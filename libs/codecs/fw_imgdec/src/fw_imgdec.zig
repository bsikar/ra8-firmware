//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig package root for `fw_imgdec`: exports stateless decoding, mux,
//! scratch, sniffing, and sfnt-guard modules directly, plus typed extern
//! bindings for the global `s_arena` / `s_scratch` singletons owned by
//! `libfw_imgdec.a`.

const fw_mem = @import("fw_mem");

pub const abi = @import("internal/types.zig");
pub const codec = @import("codec/root.zig");
pub const arena = @import("internal/arena.zig");
pub const dims = @import("internal/dims.zig");
pub const fabric = @import("internal/fabric.zig");
pub const mux = @import("internal/mux.zig");
pub const name = @import("internal/name.zig");
pub const scratch = @import("internal/scratch.zig");
pub const sniff = @import("internal/sniff.zig");
pub const stbtt_guard = @import("internal/stbtt_guard.zig");
pub const vocab = @import("internal/vocab.zig");

pub const Caps = abi.Caps;
pub const Req = abi.Req;
pub const Image = abi.Image;
pub const Geom = abi.Geom;
pub const Iface = abi.Iface;
pub const CapsFn = abi.CapsFn;
pub const DecodeFn = abi.DecodeFn;
pub const Handle = abi.Handle;
pub const Name = abi.Name;
pub const Scratch = abi.Scratch;
pub const Mux = abi.Mux;
pub const mux_max = abi.mux_max;
pub const Limits = vocab.Limits;
pub const Err = vocab.Err;
pub const Format = vocab.Format;
pub const Pixel = vocab.Pixel;

fn arenaRemaining(arena_ptr: ?*anyopaque, out: *u32) u16 {
    const self: *const fw_mem.arena.Arena = @ptrCast(@alignCast(arena_ptr orelse
        return Err.null_ptr));
    out.* = fw_mem.arena.remaining(self);
    return Err.ok;
}

fn arenaCarve(arena_ptr: ?*anyopaque, bytes: u32, alignment: u32, out: *?*anyopaque) u16 {
    const self: *fw_mem.arena.Arena = @ptrCast(@alignCast(arena_ptr orelse
        return Err.null_ptr));
    return fw_mem.arena.carve(self, bytes, alignment, out).code();
}

pub const arena_ops = arena.Ops{ .remaining = arenaRemaining, .carve = arenaCarve };

pub fn pixelBytes(pixel: u32) u32 {
    return vocab.pixelBytes(pixel);
}

pub fn sniffBytes(bytes: []const u8) vocab.Fault!u32 {
    return sniff.sniff(bytes);
}

pub fn probeDims(bytes: []const u8) vocab.Fault!Geom {
    return dims.dims(bytes);
}

pub fn scratchCarve(slot: *Scratch, arena_handle: *fw_mem.arena.Arena, bytes: u32, alignment: u32) u16 {
    slot.* = .{};
    const want = switch (scratch.carveAlign(bytes, alignment)) {
        .fault => |code| return code,
        .ok => |value| value,
    };
    var block: ?*anyopaque = null;
    const err = fw_mem.arena.carve(arena_handle, bytes, want, &block).code();
    if (err != Err.ok) return err;
    const raw: [*]u8 = @ptrCast(block orelse return Err.no_mem);
    return scratch.init(slot, raw[0..bytes]);
}

pub const arena_hooks = struct {
    extern fn ra8_img_arena_bind(arena_ptr: ?*Scratch) callconv(.c) void;
    extern fn ra8_img_arena_unbind() callconv(.c) void;

    pub fn bind(arena_ptr: ?*Scratch) void {
        ra8_img_arena_bind(arena_ptr);
    }

    pub fn unbind() void {
        ra8_img_arena_unbind();
    }
};

pub fn dimsCode(bytes: ?[*]const u8, byte_count: u32, out: ?*Geom) u16 {
    const slot = out orelse return Err.null_ptr;
    slot.* = .{};
    const raw = bytes orelse return Err.null_ptr;
    slot.* = dims.dims(raw[0..byte_count]) catch |fault| {
        slot.* = .{};
        return vocab.faultCode(fault);
    };
    return Err.ok;
}

pub const c_abi = struct {
    pub extern fn fw_imgdec_sniff(bytes: ?[*]const u8, byte_count: u32, out_format: ?*u32) callconv(.c) u16;
    pub extern fn fw_imgdec_dims(bytes: ?[*]const u8, byte_count: u32, out: ?*Geom) callconv(.c) u16;
    pub extern fn fw_imgdec_pixel_bytes(pixel: u32) callconv(.c) u32;
    pub extern fn fw_imgdec_probe(dec: ?*const Handle, bytes: ?[*]const u8, byte_count: u32, out: ?*Geom) callconv(.c) u16;
    pub extern fn fw_imgdec_mux_init(mux_ptr: ?*anyopaque) callconv(.c) u16;
    pub extern fn fw_imgdec_mux_add(mux_ptr: ?*anyopaque, dec: ?*const anyopaque) callconv(.c) u16;
    pub extern fn fw_imgdec_mux_formats(mux_ptr: ?*const anyopaque, pixel: u32, out_formats: ?*u32) callconv(.c) u16;
    pub extern fn fw_imgdec_mux_supports(mux_ptr: ?*const anyopaque, format: u32, pixel: u32, out_ok: ?*bool) callconv(.c) u16;
    pub extern fn fw_imgdec_mux_route(mux_ptr: ?*const anyopaque, format: u32, pixel: u32, out_member: ?*?*const Handle) callconv(.c) u16;
    pub extern fn fw_imgdec_mux_probe(mux_ptr: ?*const anyopaque, bytes: ?[*]const u8, byte_count: u32, pixel: u32, out_geom: ?*anyopaque, out_member: ?*?*const anyopaque) callconv(.c) u16;
    pub extern fn fw_imgdec_mux_decode(mux_ptr: ?*const anyopaque, req: ?*const anyopaque, out: ?*anyopaque) callconv(.c) u16;
    pub extern fn fw_imgdec_mux_scratch_budget(mux_ptr: ?*const anyopaque, out_bytes: ?*u32, out_align: ?*u32) callconv(.c) u16;
    pub extern fn fw_imgdec_mux_carve(mux_ptr: ?*const anyopaque, arena_ptr: ?*anyopaque, out: ?*Scratch) callconv(.c) u16;
    pub extern fn fw_imgdec_scratch_init(s: ?*Scratch, base: ?[*]u8, cap: usize) callconv(.c) u16;
    pub extern fn fw_imgdec_scratch_reset(s: ?*Scratch) callconv(.c) void;
    pub extern fn fw_imgdec_scratch_alloc(s: ?*Scratch, bytes: usize) callconv(.c) ?[*]u8;
    pub extern fn fw_imgdec_scratch_calloc(s: ?*Scratch, count: usize, size: usize) callconv(.c) ?*anyopaque;
    pub extern fn fw_imgdec_scratch_realloc(s: ?*Scratch, ptr: ?*anyopaque, old_bytes: usize, new_bytes: usize) callconv(.c) ?*anyopaque;
    pub extern fn fw_imgdec_scratch_free(s: ?*Scratch, ptr: ?*anyopaque) callconv(.c) void;
    pub extern fn fw_imgdec_scratch_high_water(s: ?*const Scratch) callconv(.c) usize;
    pub extern fn fw_imgdec_scratch_carve(out: ?*Scratch, arena_ptr: ?*anyopaque, bytes: u32, alignment: u32) callconv(.c) u16;
};
