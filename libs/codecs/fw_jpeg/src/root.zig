//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public Zig module entry point for `fw_jpeg`: baseline JPEG encoder,
//! whole-frame and striped decoder, and `fw_imgdec` adapter.

const std = @import("std");
const imgdec = @import("fw_imgdec");
pub const dec = @import("jpeg_decode.zig");
pub const enc = @import("jpeg_encode.zig");
pub const imgdec_adapter = @import("jpeg_imgdec.zig");

pub const Error = dec.Error;
pub const Dimensions = dec.Dimensions;
pub const BitReader = dec.BitReader;
pub const Htab = dec.Table;
pub const PullFn = dec.PullFn;
pub const GeomFn = dec.GeomFn;
pub const RowsFn = dec.RowsFn;

pub const decodeSlice = dec.decodeSlice;
pub const probeDimensions = dec.probeDimensions;
pub const decodeCode = dec.decodeCode;
pub const decodeStripesCode = dec.decodeStripesCode;
pub const getDimensionsCode = dec.getDimensionsCode;
pub const encodeCode = enc.encodeCode;
pub const bindImgdec = imgdec_adapter.bind;
pub const brGetBits = dec.brGetBits;
pub const htabBuild = dec.htabBuild;
pub const htabDecode = dec.htabDecode;

pub fn decode(jpeg: []const u8, out: []u8, out_w: *u16, out_h: *u16) u16 {
    if (jpeg.len > std.math.maxInt(u32) or out.len > std.math.maxInt(u32)) return @backingInt(Error.invalid_size);
    return dec.decodeCode(jpeg.ptr, @intCast(jpeg.len), out.ptr, @intCast(out.len), out_w, out_h);
}

pub fn decodeStripes(
    pull: PullFn,
    pull_ctx: ?*anyopaque,
    window: []u8,
    on_geom: GeomFn,
    on_rows: RowsFn,
    cb_ctx: ?*anyopaque,
) u16 {
    if (window.len > std.math.maxInt(u32)) return @backingInt(Error.invalid_size);
    return dec.decodeStripesCode(pull, pull_ctx, window.ptr, @intCast(window.len), on_geom, on_rows, cb_ctx);
}

pub fn getDimensions(jpeg: []const u8, out_w: *u16, out_h: *u16) u16 {
    if (jpeg.len > std.math.maxInt(u32)) return @backingInt(Error.invalid_size);
    return dec.getDimensionsCode(jpeg.ptr, @intCast(jpeg.len), out_w, out_h);
}

pub fn encode(rgb: []const u8, width: u16, height: u16, quality: u8, out: []u8, out_len: *u32) u16 {
    if (out.len > std.math.maxInt(u32)) return @backingInt(Error.invalid_size);
    return enc.encodeCode(rgb.ptr, width, height, quality, out.ptr, @intCast(out.len), out_len);
}

pub fn imgdecBind(out: *imgdec.Handle) u16 {
    return imgdec_adapter.bind(out);
}

/// Link-time compatibility seam kept solely for untouched `libs/drivers/fw_camera`
/// (`codec_jpeg_sw.zig` + `tests/backends.zig` recording fake).
extern fn fw_jpeg_sw_encode(
    rgb_buf: ?[*]const u8,
    width: u16,
    height: u16,
    quality: u8,
    out_buf: ?[*]u8,
    out_buf_len: u32,
    out_len: ?*u32,
) callconv(.c) u16;

pub const abi = struct {
    pub fn swEncode(rgb_buf: ?[*]const u8, width: u16, height: u16, quality: u8, out_buf: ?[*]u8, out_buf_len: u32, out_len: ?*u32) u16 {
        return fw_jpeg_sw_encode(rgb_buf, width, height, quality, out_buf, out_buf_len, out_len);
    }
    pub const swDecodeStripes = dec.decodeStripesCode;
    pub const swGetDimensions = dec.getDimensionsCode;
    pub fn imgdecBind(out: anytype) u16 {
        return imgdec_adapter.bind(@ptrCast(out));
    }
};
