//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `fw_jpeg` over `libfw_jpeg.a` singletons (no
//! `export fn`, no duplicate global buffers).

const std = @import("std");
const imgdec = @import("fw_imgdec");

pub const Error = enum(u16) {
    ok = 0,
    invalid_size = 0x105,
    not_supported = 0x107,
    protocol_error = 0x406,
    null_ptr = 0x504,
};

pub const PullFn = *const fn (ctx: ?*anyopaque, buf: [*]u8, cap: usize, got: *usize) callconv(.c) u16;
pub const GeomFn = *const fn (ctx: ?*anyopaque, width: u16, height: u16, channels: u8, stripe_rows: u16, out_stripe: *?[*]u8, out_stripe_cap: *u32) callconv(.c) u16;
pub const RowsFn = *const fn (ctx: ?*anyopaque, px: [*]const u8, width: u16, y0: u16, nrows: u16, channels: u8) callconv(.c) u16;

extern fn fw_jpeg_sw_decode(
    jpeg_buf: ?[*]const u8,
    jpeg_len: u32,
    out_buf: ?[*]u8,
    out_buf_len: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) u16;

extern fn fw_jpeg_sw_decode_stripes(
    pull: ?PullFn,
    pull_ctx: ?*anyopaque,
    window: ?[*]u8,
    window_cap: u32,
    on_geom: ?GeomFn,
    on_rows: ?RowsFn,
    cb_ctx: ?*anyopaque,
) callconv(.c) u16;

extern fn fw_jpeg_sw_get_dimensions(
    jpeg_buf: ?[*]const u8,
    jpeg_len: u32,
    out_w: ?*u16,
    out_h: ?*u16,
) callconv(.c) u16;

extern fn fw_jpeg_sw_encode(
    rgb_buf: ?[*]const u8,
    width: u16,
    height: u16,
    quality: u8,
    out_buf: ?[*]u8,
    out_buf_len: u32,
    out_len: ?*u32,
) callconv(.c) u16;

extern fn fw_jpeg_imgdec_bind(out: ?*imgdec.Handle) callconv(.c) u16;

pub fn decode(jpeg: []const u8, out: []u8, out_w: *u16, out_h: *u16) u16 {
    if (jpeg.len > std.math.maxInt(u32) or out.len > std.math.maxInt(u32)) return @backingInt(Error.invalid_size);
    return fw_jpeg_sw_decode(jpeg.ptr, @intCast(jpeg.len), out.ptr, @intCast(out.len), out_w, out_h);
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
    return fw_jpeg_sw_decode_stripes(pull, pull_ctx, window.ptr, @intCast(window.len), on_geom, on_rows, cb_ctx);
}

pub fn getDimensions(jpeg: []const u8, out_w: *u16, out_h: *u16) u16 {
    if (jpeg.len > std.math.maxInt(u32)) return @backingInt(Error.invalid_size);
    return fw_jpeg_sw_get_dimensions(jpeg.ptr, @intCast(jpeg.len), out_w, out_h);
}

pub fn encode(rgb: []const u8, width: u16, height: u16, quality: u8, out: []u8, out_len: *u32) u16 {
    if (out.len > std.math.maxInt(u32)) return @backingInt(Error.invalid_size);
    return fw_jpeg_sw_encode(rgb.ptr, width, height, quality, out.ptr, @intCast(out.len), out_len);
}

pub fn imgdecBind(out: *imgdec.Handle) u16 {
    return fw_jpeg_imgdec_bind(out);
}

pub const abi = struct {
    pub fn swEncode(rgb_buf: ?[*]const u8, width: u16, height: u16, quality: u8, out_buf: ?[*]u8, out_buf_len: u32, out_len: ?*u32) u16 {
        return fw_jpeg_sw_encode(rgb_buf, width, height, quality, out_buf, out_buf_len, out_len);
    }
    pub fn swDecodeStripes(pull: ?PullFn, pull_ctx: ?*anyopaque, window: ?[*]u8, window_cap: u32, on_geom: ?GeomFn, on_rows: ?RowsFn, cb_ctx: ?*anyopaque) u16 {
        return fw_jpeg_sw_decode_stripes(pull, pull_ctx, window, window_cap, on_geom, on_rows, cb_ctx);
    }
    pub fn swGetDimensions(jpeg_buf: ?[*]const u8, jpeg_len: u32, out_w: ?*u16, out_h: ?*u16) u16 {
        return fw_jpeg_sw_get_dimensions(jpeg_buf, jpeg_len, out_w, out_h);
    }
    pub fn imgdecBind(out: anytype) u16 {
        return fw_jpeg_imgdec_bind(@ptrCast(out));
    }
};
