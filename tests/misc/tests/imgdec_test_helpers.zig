// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig imgdec & arena test helpers for `tests/misc/tests/ra8_imgdec*.zig`.

const fw_core = @import("fw_core");
const err = fw_core.err;
const fw_mem = @import("fw_mem");
const fw_imgdec = @import("fw_imgdec");

pub const Ra8Err = err.Err;
pub const ok = err.ok;
pub const fail = err.fail;
pub const no_mem = err.no_mem;
pub const invalid_arg = err.invalid_arg;
pub const invalid_state = err.invalid_state;
pub const invalid_size = err.invalid_size;
pub const not_found = err.not_found;
pub const not_supported = err.not_supported;
pub const busy = err.busy;
pub const not_initialized = err.not_initialized;
pub const crc_mismatch = err.crc_mismatch;
pub const null_ptr = err.null_ptr;
pub const out_of_range = err.out_of_range;

// ---- Arena (fw_mem.arena) ------------------------------------------------
pub const FwArena = fw_mem.arena.Arena;

pub fn fw_arena_init(arena: ?*FwArena, base: ?*anyopaque, size: u32) Ra8Err {
    const self = arena orelse return null_ptr;
    const region = base orelse return null_ptr;
    return fw_mem.arena.init(self, @ptrCast(region), size).code();
}

pub fn fw_arena_carve(arena: ?*FwArena, bytes: u32, alignment: u32, out_ptr: ?*?*anyopaque) Ra8Err {
    const self = arena orelse return null_ptr;
    const dst = out_ptr orelse return null_ptr;
    return fw_mem.arena.carve(self, bytes, alignment, dst).code();
}

pub fn fw_arena_remaining(arena: ?*const FwArena, out_remaining: ?*u32) Ra8Err {
    const self = arena orelse return null_ptr;
    const dst = out_remaining orelse return null_ptr;
    dst.* = fw_mem.arena.remaining(self);
    return ok;
}

pub fn fw_arena_high_water(arena: ?*const FwArena, out_high_water: ?*u32) Ra8Err {
    const self = arena orelse return null_ptr;
    const dst = out_high_water orelse return null_ptr;
    dst.* = fw_mem.arena.highWater(self);
    return ok;
}

pub fn fw_arena_reset(arena: ?*FwArena) Ra8Err {
    const self = arena orelse return null_ptr;
    fw_mem.arena.reset(self);
    return ok;
}

// ---- Imgdec (fw_imgdec) --------------------------------------------------
pub const FwImgdecFormat = u32;
pub const ra8_imgdec_format_none: FwImgdecFormat = fw_imgdec.Format.none;
pub const ra8_imgdec_format_jpeg: FwImgdecFormat = fw_imgdec.Format.jpeg;
pub const ra8_imgdec_format_png: FwImgdecFormat = fw_imgdec.Format.png;
pub const ra8_imgdec_format_webp: FwImgdecFormat = fw_imgdec.Format.webp;
pub const ra8_imgdec_format_gif: FwImgdecFormat = fw_imgdec.Format.gif;
pub const ra8_imgdec_format_bmp: FwImgdecFormat = fw_imgdec.Format.bmp;
pub const ra8_imgdec_format_tga: FwImgdecFormat = fw_imgdec.Format.tga;

pub const FwImgdecPixel = u32;
pub const ra8_imgdec_pixel_none: FwImgdecPixel = fw_imgdec.Pixel.none;
pub const ra8_imgdec_pixel_grey8: FwImgdecPixel = fw_imgdec.Pixel.grey8;
pub const ra8_imgdec_pixel_rgb888: FwImgdecPixel = fw_imgdec.Pixel.rgb888;
pub const ra8_imgdec_pixel_rgba8888: FwImgdecPixel = fw_imgdec.Pixel.rgba8888;

pub const FwImgdecLimits = u32;
pub const ra8_imgdec_dim_max: FwImgdecLimits = fw_imgdec.Limits.dim_max;
pub const ra8_imgdec_format_mask: FwImgdecLimits = fw_imgdec.Format.mask;
pub const ra8_imgdec_pixel_mask: FwImgdecLimits = fw_imgdec.Pixel.mask;
pub const ra8_imgdec_sniff_bytes: FwImgdecLimits = fw_imgdec.Limits.sniff_bytes;
pub const ra8_imgdec_dims_bytes: FwImgdecLimits = fw_imgdec.Limits.dims_bytes;

pub const FwImgdecScratchLimits = u32;
pub const ra8_imgdec_scratch_align: FwImgdecScratchLimits = 16;

pub const FwImgdecCaps = fw_imgdec.Caps;
pub const FwImgdecImage = fw_imgdec.Image;
pub const FwImgdecGeom = fw_imgdec.Geom;
pub const FwImgdecScratch = fw_imgdec.Scratch;
pub const FwImgdecReq = fw_imgdec.Req;
pub const fw_imgdec_caps_fn = ?fw_imgdec.CapsFn;
pub const fw_imgdec_decode_fn = ?fw_imgdec.DecodeFn;
pub const FwImgdecIface = fw_imgdec.Iface;
pub const FwImgdec = fw_imgdec.Handle;
pub const FwImgdecName = fw_imgdec.Name;

pub fn fw_imgdec_pixel_bytes(pixel: FwImgdecPixel) u32 {
    return fw_imgdec.pixelBytes(pixel);
}

pub fn fw_imgdec_sniff(bytes: ?[*]const u8, byte_count: u32, out: ?*FwImgdecFormat) Ra8Err {
    const slot = out orelse return null_ptr;
    slot.* = ra8_imgdec_format_none;
    const raw = bytes orelse return null_ptr;
    slot.* = fw_imgdec.sniffBytes(raw[0..byte_count]) catch |fault| {
        slot.* = ra8_imgdec_format_none;
        return fw_imgdec.vocab.faultCode(fault);
    };
    return ok;
}

pub fn fw_imgdec_get_caps(dec: ?*const FwImgdec, out: ?*FwImgdecCaps) Ra8Err {
    const slot = out orelse return null_ptr;
    const handle = dec orelse return null_ptr;
    return fw_imgdec.fabric.fetchCaps(handle, slot);
}

pub fn fw_imgdec_supports(dec: ?*const FwImgdec, format: FwImgdecFormat, pixel: FwImgdecPixel, out_ok: ?*bool) Ra8Err {
    const slot = out_ok orelse return null_ptr;
    const handle = dec orelse {
        slot.* = false;
        return null_ptr;
    };
    return fw_imgdec.fabric.supports(handle, format, pixel, slot);
}

pub fn fw_imgdec_decode(dec: ?*const FwImgdec, req: ?*const FwImgdecReq, out: ?*FwImgdecImage) Ra8Err {
    const slot = out orelse return null_ptr;
    const handle = dec orelse return null_ptr;
    const request = req orelse {
        slot.* = .{};
        return null_ptr;
    };
    return fw_imgdec.fabric.decode(handle, request, slot, fw_imgdec.arena_ops);
}

pub fn fw_imgdec_dims(bytes: ?[*]const u8, byte_count: u32, out: ?*FwImgdecGeom) Ra8Err {
    const slot = out orelse return null_ptr;
    slot.* = .{};
    const raw = bytes orelse return null_ptr;
    const geom = fw_imgdec.probeDims(raw[0..byte_count]) catch |fault| {
        slot.* = .{};
        return fw_imgdec.vocab.faultCode(fault);
    };
    slot.* = geom;
    return ok;
}

pub fn fw_imgdec_probe(dec: ?*const FwImgdec, bytes: ?[*]const u8, byte_count: u32, out: ?*FwImgdecGeom) Ra8Err {
    const slot = out orelse return null_ptr;
    const handle = dec orelse return null_ptr;
    const raw = bytes orelse return null_ptr;
    slot.* = .{};
    return fw_imgdec.fabric.probe(handle, raw[0..byte_count], slot);
}

pub fn fw_imgdec_name(format: FwImgdecFormat, out: ?*FwImgdecName) Ra8Err {
    const slot = out orelse return null_ptr;
    slot.* = .{};
    const row = fw_imgdec.name.name(format) catch |fault| return fw_imgdec.vocab.faultCode(fault);
    const abi_name = fw_imgdec.name.toAbi(row);
    slot.* = .{ .format = abi_name.format, .ext = abi_name.ext, .mime = abi_name.mime };
    return ok;
}

pub fn fw_imgdec_identify(bytes: ?[*]const u8, byte_count: u32, out: ?*FwImgdecName) Ra8Err {
    const slot = out orelse return null_ptr;
    slot.* = .{};
    const raw = bytes orelse return null_ptr;
    const row = fw_imgdec.name.identify(raw[0..byte_count]) catch |fault| return fw_imgdec.vocab.faultCode(fault);
    const abi_name = fw_imgdec.name.toAbi(row);
    slot.* = .{ .format = abi_name.format, .ext = abi_name.ext, .mime = abi_name.mime };
    return ok;
}

pub fn fw_imgdec_scratch_init(scratch: ?*FwImgdecScratch, base: ?*anyopaque, cap: usize) Ra8Err {
    const slot = scratch orelse return invalid_arg;
    if (base == null) {
        slot.* = .{};
        return invalid_arg;
    }
    const raw: [*]u8 = @ptrCast(base.?);
    return fw_imgdec.scratch.init(slot, raw[0..cap]);
}

pub fn fw_imgdec_scratch_reset(scratch: ?*FwImgdecScratch) void {
    const slot = scratch orelse return;
    fw_imgdec.scratch.reset(slot);
}

pub fn fw_imgdec_scratch_alloc(scratch: ?*FwImgdecScratch, bytes: usize) ?*anyopaque {
    const slot = scratch orelse return null;
    return @ptrCast(fw_imgdec.scratch.alloc(slot, bytes));
}

pub fn fw_imgdec_scratch_calloc(scratch: ?*FwImgdecScratch, count: usize, size: usize) ?*anyopaque {
    const slot = scratch orelse return null;
    return @ptrCast(fw_imgdec.scratch.calloc(slot, count, size));
}

pub fn fw_imgdec_scratch_realloc(scratch: ?*FwImgdecScratch, ptr: ?*anyopaque, old_bytes: usize, new_bytes: usize) ?*anyopaque {
    const slot = scratch orelse return null;
    const old_ptr: ?[*]u8 = if (ptr) |raw| @ptrCast(raw) else null;
    return @ptrCast(fw_imgdec.scratch.realloc(slot, old_ptr, old_bytes, new_bytes));
}

pub fn fw_imgdec_scratch_free(scratch: ?*FwImgdecScratch, ptr: ?*anyopaque) void {
    const slot = scratch orelse return;
    const block: ?[*]u8 = if (ptr) |raw| @ptrCast(raw) else null;
    fw_imgdec.scratch.free(slot, block);
}

pub fn fw_imgdec_scratch_carve(scratch: ?*FwImgdecScratch, arena: ?*FwArena, bytes: u32, alignment: u32) Ra8Err {
    const slot = scratch orelse return invalid_arg;
    slot.* = .{};
    const arena_handle = arena orelse return invalid_arg;
    return fw_imgdec.scratchCarve(slot, arena_handle, bytes, alignment);
}

pub fn fw_imgdec_scratch_high_water(scratch: ?*const FwImgdecScratch) usize {
    const slot = scratch orelse return 0;
    return fw_imgdec.scratch.highWater(slot);
}
