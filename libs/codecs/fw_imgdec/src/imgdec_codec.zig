//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig adapter exposing `fw_imgdec.codec` as an `fw_imgdec.Handle`
//! backend (`bind`).

pub const codec = @import("codec/root.zig");
const imgdec = codec;
const types = @import("internal/types.zig");
const vocab = @import("internal/vocab.zig");

pub const Err = vocab.Err;
pub const Caps = types.Caps;
pub const Req = types.Req;
pub const Image = types.Image;
pub const Scratch = types.Scratch;
pub const CapsFn = types.CapsFn;
pub const DecodeFn = types.DecodeFn;
pub const Iface = types.Iface;
pub const Handle = types.Handle;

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

fn getCaps(_: ?*anyopaque, out: *Caps) u16 {
    out.* = .{
        .formats = imgdec.FormatMask.supported,
        .pixels = imgdec.PixelMask.supported,
        .scratch_bytes = 0,
        .scratch_align = imgdec.Limits.scratch_align,
        .dim_max = imgdec.Limits.dim_max,
        .streams = true,
    };
    return Err.ok;
}

fn decodeEntry(ctx: ?*anyopaque, req: *const Req, out: *Image) u16 {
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

/// Bind the first-party Zig PNG/JPEG/BMP/GIF decoder into a `Handle`.
pub fn bind(out: ?*Handle, scratch: ?*Scratch) u16 {
    const handle = out orelse return Err.null_ptr;
    const buf = scratch orelse return Err.null_ptr;
    if (buf.base == null or buf.cap == 0) return Err.invalid_arg;
    handle.* = .{
        .iface = &vtable,
        .ctx = @ptrCast(buf),
    };
    return Err.ok;
}

pub const fw_imgdec_bind = bind;
