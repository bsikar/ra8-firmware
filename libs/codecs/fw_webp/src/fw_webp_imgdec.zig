//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_imgdec` backend adapter over `fw_webp`: provides the vtable, caps
//! record, and decode hook that pre-flights container geometry and destination
//! bounds before calling `fw_webp.decodeRgbaCode`.

const std = @import("std");
const fw_core = @import("fw_core");
const imgdec = @import("fw_imgdec");
const webp = @import("fw_webp.zig");

const Scratch = imgdec.Scratch;
const Caps = imgdec.Caps;
const Req = imgdec.Req;
const Image = imgdec.Image;
const Iface = imgdec.Iface;
const Dec = imgdec.Handle;

const ok: u16 = fw_core.err.ok;
const err_invalid_state: u16 = fw_core.err.invalid_state;
const err_invalid_size: u16 = fw_core.err.invalid_size;
const err_not_supported: u16 = fw_core.err.not_supported;
const err_validation_failed: u16 = fw_core.err.validation_failed;
const err_null_ptr: u16 = fw_core.err.null_ptr;

const format_webp: u32 = imgdec.Format.webp;
const pixel_rgba8888: u32 = imgdec.Pixel.rgba8888;
const max_dim: u32 = webp.max_dim;
const bytes_per_px: u32 = webp.bytes_per_px;

const chunk_ofs: u32 = 12;
const body_ofs: u32 = 20;
const vp8x_flag_ofs: u32 = 20;
const vp8x_min: u32 = 21;
const vp8l_min: u32 = 25;
const alpha_bit: u8 = 0x10;
const l8_sig: u8 = 0x2F;
const l8_shift: u5 = 28;

const tag: [*:0]const u8 = "fw_webp_imgdec";

fn logError(message: [*:0]const u8) void {
    fw_core.log.emitError(tag, message);
}

comptime {
    if (@as(u64, max_dim) * @as(u64, max_dim) * @as(u64, bytes_per_px) > std.math.maxInt(u32)) {
        @compileError("fw_webp_imgdec: a dim_max surface must not overflow a 32-bit byte count");
    }
    if (@sizeOf(usize) < @sizeOf(u32)) {
        @compileError("fw_webp_imgdec: a request length must fit a usize");
    }
}

fn probe(req: *const Req, out_w: *u32, out_h: *u32) u16 {
    const bytes = req.bytes orelse return err_null_ptr;
    const geom = imgdec.probeDims(bytes[0..req.byte_count]) catch |fault| {
        return imgdec.vocab.faultCode(fault);
    };
    if (geom.format != req.format) return err_not_supported;
    if (geom.width_px > max_dim or geom.height_px > max_dim) return err_invalid_size;
    out_w.* = geom.width_px;
    out_h.* = geom.height_px;
    return ok;
}

fn dstOk(req: *const Req, src_h: u32, packed_row: u32, out_span: *u32, out_used: *u32) u16 {
    const stride = if (req.dst_stride != 0) req.dst_stride else packed_row;
    if (stride < packed_row) return err_invalid_size;
    if (stride > std.math.maxInt(i32)) return err_invalid_size;

    const full_span = std.math.mul(u64, @as(u64, stride), @as(u64, src_h)) catch return err_invalid_size;
    if (full_span > req.dst_bytes) return err_invalid_size;

    const used = full_span - (stride - packed_row);
    out_span.* = @intCast(full_span);
    out_used.* = @intCast(used);
    return ok;
}

fn hadAlpha(bytes: []const u8) bool {
    if (bytes.len >= chunk_ofs + 4) {
        const fourcc = bytes[chunk_ofs..][0..4];
        if (std.mem.eql(u8, fourcc, "VP8X") and bytes.len >= vp8x_min) {
            return (bytes[vp8x_flag_ofs] & alpha_bit) != 0;
        }
        if (std.mem.eql(u8, fourcc, "VP8L") and bytes.len >= vp8l_min and bytes[body_ofs] == l8_sig) {
            const word = std.mem.readInt(u32, bytes[body_ofs + 1 ..][0..4], .little);
            return ((word >> l8_shift) & 1) != 0;
        }
    }
    return false;
}

fn getCaps(ctx: ?*anyopaque, out: *Caps) u16 {
    _ = ctx;
    out.* = .{
        .formats = format_webp,
        .pixels = pixel_rgba8888,
        .scratch_bytes = 0,
        .scratch_align = 0,
        .dim_max = max_dim,
        .streams = false,
    };
    return ok;
}

fn decode(ctx: ?*anyopaque, req: *const Req, out: *Image) u16 {
    const raw_ctx = ctx orelse return err_invalid_state;
    if (@intFromPtr(raw_ctx) % @alignOf(Scratch) != 0) return err_invalid_state;
    const arena_ptr: *Scratch = @ptrCast(@alignCast(raw_ctx));
    if (req.want != pixel_rgba8888) return err_not_supported;

    var src_w: u32 = 0;
    var src_h: u32 = 0;
    const geom = probe(req, &src_w, &src_h);
    if (geom != ok) {
        logError("decode: header rejected");
        return geom;
    }

    const bpp = imgdec.pixelBytes(req.want);
    const packed_row: u32 = src_w * bpp;
    const stride: u32 = if (req.dst_stride != 0) req.dst_stride else packed_row;
    var span: u32 = 0;
    var used: u32 = 0;
    const fits = dstOk(req, src_h, packed_row, &span, &used);
    if (fits != ok) {
        logError("decode: destination cannot hold the surface");
        return fits;
    }

    const src_ptr = req.bytes orelse return err_null_ptr;
    const dst_ptr = req.dst orelse return err_null_ptr;
    var got_w: u32 = 0;
    var got_h: u32 = 0;
    const err = webp.decodeRgbaCode(
        src_ptr[0..req.byte_count],
        arena_ptr,
        dst_ptr[0..span],
        stride,
        &got_w,
        &got_h,
    );
    if (err != ok) {
        logError("decode: decoder refused the image");
        return err;
    }

    if (got_w != src_w or got_h != src_h) {
        logError("decode: decoded geometry disagrees with the header");
        return err_validation_failed;
    }

    out.* = .{
        .width_px = src_w,
        .height_px = src_h,
        .stride = stride,
        .used_bytes = used,
        .format = req.format,
        .pixel = req.want,
        .had_alpha = hadAlpha(src_ptr[0..req.byte_count]),
    };
    return ok;
}

const iface = Iface{ .get_caps = getCaps, .decode = decode };

/// Bind the WebP decoder as an `fw_imgdec.Handle` backend using caller-owned `scratch`.
pub fn bind(out: ?*Dec, scratch: ?*Scratch) u16 {
    const handle = out orelse {
        logError("bind: null handle");
        return err_null_ptr;
    };
    const arena_ptr = scratch orelse {
        logError("bind: null scratch");
        return err_null_ptr;
    };
    handle.* = .{ .iface = &iface, .ctx = arena_ptr };
    return ok;
}
