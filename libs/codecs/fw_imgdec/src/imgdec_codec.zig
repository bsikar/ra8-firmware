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

// ---- Inlined from tests/codec/abi.zig ----
test {
    _ = codec;
}

const abi = @This();
const test_std = @import("std");
const fixtures = @import("fixtures");

test "fw_imgdec_bind caps, sniffed PNG/JPEG decode, high-water, and error mapping" {
    var backing: [128 * 1024]u8 align(16) = undefined;
    var c_scratch = abi.Scratch{
        .base = &backing,
        .cap = backing.len,
    };
    var handle: abi.Handle = .{};

    // Null / invalid bind checks
    try test_std.testing.expectEqual(abi.Err.null_ptr, abi.fw_imgdec_bind(null, &c_scratch));
    try test_std.testing.expectEqual(abi.Err.null_ptr, abi.fw_imgdec_bind(&handle, null));
    var empty_scratch: abi.Scratch = .{};
    try test_std.testing.expectEqual(abi.Err.invalid_arg, abi.fw_imgdec_bind(&handle, &empty_scratch));

    // Valid bind
    try test_std.testing.expectEqual(abi.Err.ok, abi.fw_imgdec_bind(&handle, &c_scratch));
    try test_std.testing.expect(handle.iface != null);
    try test_std.testing.expect(handle.ctx != null);

    const iface = handle.iface.?;
    var caps: abi.Caps = .{};
    try test_std.testing.expectEqual(abi.Err.ok, iface.get_caps.?(handle.ctx, &caps));
    try test_std.testing.expectEqual(imgdec.FormatMask.supported, caps.formats);
    try test_std.testing.expectEqual(imgdec.PixelMask.supported, caps.pixels);
    try test_std.testing.expectEqual(imgdec.Limits.dim_max, caps.dim_max);
    try test_std.testing.expect(caps.streams);

    // Decode Pillow RGBA PNG via C ABI with sniff (format = 0)
    var dst_png: [19 * 13 * 4]u8 = undefined;
    const req_png = abi.Req{
        .bytes = &fixtures.png_pillow_rgba,
        .byte_count = fixtures.png_pillow_rgba.len,
        .dst = &dst_png,
        .dst_bytes = dst_png.len,
        .dst_stride = 0,
        .format = imgdec.FormatMask.none,
        .want = imgdec.PixelMask.rgba8888,
    };
    var out_png: abi.Image = .{};
    try test_std.testing.expectEqual(abi.Err.ok, iface.decode.?(handle.ctx, &req_png, &out_png));
    try test_std.testing.expectEqual(@as(u32, 19), out_png.width_px);
    try test_std.testing.expectEqual(@as(u32, 13), out_png.height_px);
    try test_std.testing.expectEqual(imgdec.FormatMask.png, out_png.format);
    try test_std.testing.expect(out_png.had_alpha);
    try test_std.testing.expectEqualSlices(u8, &fixtures.png_pillow_rgba_ref, &dst_png);
    try test_std.testing.expect(c_scratch.high_water > 0);
    try test_std.testing.expectEqual(@as(usize, 0), c_scratch.offset);

    // Decode Progressive JPEG via C ABI into Grey8
    var dst_jpg: [19 * 13]u8 = undefined;
    const req_jpg = abi.Req{
        .bytes = &fixtures.jpg_prog_gray,
        .byte_count = fixtures.jpg_prog_gray.len,
        .dst = &dst_jpg,
        .dst_bytes = dst_jpg.len,
        .dst_stride = 0,
        .format = imgdec.FormatMask.jpeg,
        .want = imgdec.PixelMask.grey8,
    };
    var out_jpg: abi.Image = .{};
    try test_std.testing.expectEqual(abi.Err.ok, iface.decode.?(handle.ctx, &req_jpg, &out_jpg));
    try test_std.testing.expectEqual(@as(u32, 19), out_jpg.width_px);
    try test_std.testing.expectEqual(@as(u32, 13), out_jpg.height_px);
    try test_std.testing.expectEqual(imgdec.FormatMask.jpeg, out_jpg.format);
    try test_std.testing.expect(!out_jpg.had_alpha);

    // Error mapping: destination too small -> invalid_size
    const req_small = abi.Req{
        .bytes = &fixtures.png_pillow_rgba,
        .byte_count = fixtures.png_pillow_rgba.len,
        .dst = &dst_png,
        .dst_bytes = 8,
        .format = imgdec.FormatMask.png,
        .want = imgdec.PixelMask.rgba8888,
    };
    try test_std.testing.expectEqual(abi.Err.invalid_size, iface.decode.?(handle.ctx, &req_small, &out_png));

    // Unsupported pixel layout -> not_supported
    const req_bad_px = abi.Req{
        .bytes = &fixtures.png_pillow_rgba,
        .byte_count = fixtures.png_pillow_rgba.len,
        .dst = &dst_png,
        .dst_bytes = dst_png.len,
        .format = imgdec.FormatMask.png,
        .want = 0x80,
    };
    try test_std.testing.expectEqual(abi.Err.not_supported, iface.decode.?(handle.ctx, &req_bad_px, &out_png));
}
