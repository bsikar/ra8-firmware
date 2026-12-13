//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI adapter exposing `ra8_zig_imgdec` as a drop-in `ra8_imgdec` backend
//! (`ra8_zig_imgdec_bind`), matching the ABI layout of `libs/ra8_imgdec/inc/`.

const std = @import("std");
const imgdec = @import("ra8_zig_imgdec");

/// Mirrored `ra8_err_t` codes from `libs/ra8_imgdec/src/internal/vocab.zig`.
pub const Err = struct {
    pub const ok: u16 = 0;
    pub const no_mem: u16 = 0x102;
    pub const invalid_arg: u16 = 0x103;
    pub const invalid_state: u16 = 0x104;
    pub const invalid_size: u16 = 0x105;
    pub const not_found: u16 = 0x106;
    pub const not_supported: u16 = 0x107;
    pub const null_ptr: u16 = 0x504;
};

/// `ra8_imgdec_caps_t`.
pub const Caps = extern struct {
    formats: u32 = 0,
    pixels: u32 = 0,
    scratch_bytes: u32 = 0,
    scratch_align: u32 = 0,
    dim_max: u32 = 0,
    streams: bool = false,
};

/// `ra8_imgdec_req_t`.
pub const Req = extern struct {
    bytes: ?[*]const u8 = null,
    byte_count: u32 = 0,
    arena: ?*anyopaque = null,
    dst: ?[*]u8 = null,
    dst_bytes: u32 = 0,
    dst_stride: u32 = 0,
    format: u32 = 0,
    want: u32 = 0,
};

/// `ra8_imgdec_image_t`.
pub const Image = extern struct {
    width_px: u32 = 0,
    height_px: u32 = 0,
    stride: u32 = 0,
    used_bytes: u32 = 0,
    format: u32 = 0,
    pixel: u32 = 0,
    had_alpha: bool = false,
};

/// `ra8_imgdec_scratch_t`.
pub const Scratch = extern struct {
    base: ?[*]u8 = null,
    cap: usize = 0,
    offset: usize = 0,
    live: usize = 0,
    high_water: usize = 0,
};

pub const CapsFn = *const fn (ctx: ?*anyopaque, out: *Caps) callconv(.c) u16;
pub const DecodeFn = *const fn (ctx: ?*anyopaque, req: *const Req, out: *Image) callconv(.c) u16;

/// `ra8_imgdec_iface_t`.
pub const Iface = extern struct {
    get_caps: ?CapsFn = null,
    decode: ?DecodeFn = null,
};

/// `ra8_imgdec_t`.
pub const Handle = extern struct {
    iface: ?*const Iface = null,
    ctx: ?*anyopaque = null,
};

const ptr_bytes = @sizeOf(usize);
comptime {
    std.debug.assert(@sizeOf(Caps) == 24);
    std.debug.assert(@sizeOf(Req) == 4 * ptr_bytes + 16);
    std.debug.assert(@sizeOf(Image) == 28);
    std.debug.assert(@sizeOf(Scratch) == 5 * ptr_bytes);
    std.debug.assert(@sizeOf(Iface) == 2 * ptr_bytes);
    std.debug.assert(@sizeOf(Handle) == 2 * ptr_bytes);
}

fn mapError(err: imgdec.DecodeError) u16 {
    return switch (err) {
        error.UnsupportedFormat => Err.not_supported,
        error.TruncatedData, error.CorruptData => Err.not_supported,
        error.InvalidDimensions, error.DestinationTooSmall => Err.invalid_size,
        error.OutOfScratch => Err.no_mem,
        error.InvalidArgument => Err.invalid_arg,
        error.SinkError => Err.invalid_state,
    };
}

fn mapPixel(want: u32) ?imgdec.PixelFormat {
    return switch (want) {
        imgdec.PixelMask.grey8 => .gray8,
        imgdec.PixelMask.rgb888 => .rgb888,
        imgdec.PixelMask.rgba8888 => .rgba8888,
        else => null,
    };
}

fn getCaps(_: ?*anyopaque, out: *Caps) callconv(.c) u16 {
    out.* = .{
        .formats = imgdec.FormatMask.supported,
        .pixels = imgdec.PixelMask.supported,
        // Scratch is supplied via `ra8_zig_imgdec_bind`'s caller-owned `Scratch`,
        // matching `ra8_img_imgdec_bind` so callers do not double-carve from `req->arena`.
        .scratch_bytes = 0,
        .scratch_align = imgdec.Limits.scratch_align,
        .dim_max = imgdec.Limits.dim_max,
        .streams = true,
    };
    return Err.ok;
}

fn decodeEntry(ctx: ?*anyopaque, req: *const Req, out: *Image) callconv(.c) u16 {
    out.* = .{};
    const c_scratch: *Scratch = @ptrCast(@alignCast(ctx orelse return Err.invalid_state));
    const base = c_scratch.base orelse return Err.invalid_state;
    if (c_scratch.cap == 0) return Err.no_mem;

    const bytes_ptr = req.bytes orelse return Err.null_ptr;
    const dst_ptr = req.dst orelse return Err.null_ptr;
    if (req.byte_count == 0 or req.dst_bytes == 0) return Err.invalid_size;

    const fmt = if (req.format == imgdec.FormatMask.none)
        null
    else
        imgdec.Format.fromMaskBit(req.format) orelse return Err.not_supported;

    const want = mapPixel(req.want) orelse return Err.not_supported;

    var arena = imgdec.ScratchArena.init(base[0..c_scratch.cap]);
    const res = imgdec.decode(
        bytes_ptr[0..req.byte_count],
        &arena,
        dst_ptr[0..req.dst_bytes],
        .{
            .format = fmt,
            .pixel_format = want,
            .dst_stride = req.dst_stride,
        },
    ) catch |err| {
        if (arena.highWater() > c_scratch.high_water) {
            c_scratch.high_water = arena.highWater();
        }
        return mapError(err);
    };

    if (arena.highWater() > c_scratch.high_water) {
        c_scratch.high_water = arena.highWater();
    }
    c_scratch.offset = 0;
    c_scratch.live = 0;

    out.* = .{
        .width_px = res.width,
        .height_px = res.height,
        .stride = res.stride,
        .used_bytes = res.used_bytes,
        .format = res.format.maskBit(),
        .pixel = req.want,
        .had_alpha = res.had_alpha,
    };
    return Err.ok;
}

const vtable: Iface = .{
    .get_caps = getCaps,
    .decode = decodeEntry,
};

/// Bind the first-party Zig PNG/JPEG/BMP decoder into an `ra8_imgdec_t` handle.
export fn ra8_zig_imgdec_bind(out: ?*Handle, scratch: ?*Scratch) callconv(.c) u16 {
    const handle = out orelse return Err.null_ptr;
    const buf = scratch orelse return Err.null_ptr;
    if (buf.base == null or buf.cap == 0) return Err.invalid_arg;
    handle.* = .{
        .iface = &vtable,
        .ctx = @ptrCast(buf),
    };
    return Err.ok;
}
