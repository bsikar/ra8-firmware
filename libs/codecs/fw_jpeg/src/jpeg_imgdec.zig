//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig `fw_imgdec` backend over `fw_jpeg`.

const imgdec = @import("fw_imgdec");
const policy = @import("internal/imgdec.zig");
const jpeg_decode = @import("jpeg_decode.zig");

pub const Error = enum(u16) {
    ok = 0,
    invalid_size = 0x105,
    not_supported = 0x107,
    null_ptr = 0x504,
};

const tag: [*:0]const u8 = "fw_jpeg_imgdec";
const logEmitError = @import("fw_core").log.emitError;

const Caps = imgdec.Caps;
const Request = imgdec.Req;
const Image = imgdec.Image;
const Interface = imgdec.Iface;
const Handle = imgdec.Handle;

fn caps(ctx: ?*anyopaque, out: *Caps) u16 {
    _ = ctx;
    out.* = .{
        .formats = imgdec.Format.jpeg,
        .pixels = imgdec.Pixel.rgb888,
        .scratch_bytes = 0,
        .scratch_align = 0,
        .dim_max = policy.limits.dim_max,
        .streams = false,
    };
    return @backingInt(Error.ok);
}

fn probe(req: *const Request, out_w: *u16, out_h: *u16) u16 {
    const bytes = req.bytes orelse return @backingInt(Error.null_ptr);
    const err = jpeg_decode.getDimensionsCode(bytes, req.byte_count, out_w, out_h);
    if (err != @backingInt(Error.ok)) return err;
    if (!policy.withinDimMax(out_w.*, out_h.*)) return @backingInt(Error.invalid_size);
    return @backingInt(Error.ok);
}

fn decode(ctx: ?*anyopaque, req: *const Request, out: *Image) u16 {
    _ = ctx;
    var width: u16 = 0;
    var height: u16 = 0;
    const probed = probe(req, &width, &height);
    if (probed != @backingInt(Error.ok)) return probed;

    const stride = policy.rowStride(width);
    const need = policy.surfaceBytes(width, height);
    switch (policy.destination(req.dst_stride, req.dst_bytes, stride, need)) {
        .ok => {},
        .too_small => return @backingInt(Error.invalid_size),
        .padded => return @backingInt(Error.not_supported),
    }

    const source = req.bytes orelse return @backingInt(Error.null_ptr);
    const destination = req.dst orelse return @backingInt(Error.null_ptr);
    var decoded_w: u16 = 0;
    var decoded_h: u16 = 0;
    const err = jpeg_decode.decodeCode(
        source,
        req.byte_count,
        destination,
        req.dst_bytes,
        &decoded_w,
        &decoded_h,
    );
    if (err != @backingInt(Error.ok)) return err;

    out.* = .{
        .width_px = decoded_w,
        .height_px = decoded_h,
        .stride = policy.rowStride(decoded_w),
        .used_bytes = policy.surfaceBytes(decoded_w, decoded_h),
        .format = imgdec.Format.jpeg,
        .pixel = imgdec.Pixel.rgb888,
        .had_alpha = false,
    };
    return @backingInt(Error.ok);
}

const interface: Interface = .{ .get_caps = caps, .decode = decode };

/// Bind the software JPEG codec into an `fw_imgdec.Handle`.
pub fn bind(out: ?*Handle) u16 {
    const handle = out orelse {
        logEmitError(tag, "bind: null out");
        return @backingInt(Error.null_ptr);
    };
    handle.* = .{ .iface = &interface, .ctx = null };
    return @backingInt(Error.ok);
}
