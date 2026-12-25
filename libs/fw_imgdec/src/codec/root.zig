//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! First-party freestanding Zig 0.17.0 image decoder (`fw_imgdec`)
//! supporting BMP, PNG (all filter types + Adam7 + inflate + palette/alpha),
//! and Baseline + Progressive JPEG over a caller-owned bounded `ScratchArena`.

const std = @import("std");

pub const types = @import("types.zig");
pub const scratch_mod = @import("scratch.zig");
pub const pixel = @import("pixel.zig");
pub const inflate = @import("inflate.zig");
pub const bmp = @import("bmp.zig");
pub const gif = @import("gif.zig");
pub const png = @import("png.zig");
pub const jpeg = @import("jpeg.zig");
pub const jpeg_huff = @import("jpeg_huff.zig");
pub const jpeg_idct = @import("jpeg_idct.zig");

pub const Format = types.Format;
pub const FormatMask = types.FormatMask;
pub const PixelFormat = types.PixelFormat;
pub const PixelMask = types.PixelMask;
pub const Limits = types.Limits;
pub const DecodeError = types.DecodeError;
pub const ImageInfo = types.ImageInfo;
pub const DecodedImage = types.DecodedImage;
pub const DecodeOptions = types.DecodeOptions;
pub const RowSink = types.RowSink;
pub const ScratchArena = scratch_mod.ScratchArena;

/// Identify image container format from leading magic bytes.
pub fn sniff(data: []const u8) ?Format {
    if (data.len >= 8 and std.mem.eql(u8, data[0..8], &png.signature)) {
        return .png;
    }
    if (data.len >= 3 and data[0] == 0xFF and data[1] == 0xD8 and data[2] == 0xFF) {
        return .jpeg;
    }
    if (data.len >= 6 and (std.mem.eql(u8, data[0..6], "GIF87a") or std.mem.eql(u8, data[0..6], "GIF89a"))) {
        return .gif;
    }
    if (data.len >= 2 and data[0] == 'B' and data[1] == 'M') {
        return .bmp;
    }
    return null;
}

/// Probe image dimensions for the selected format subset.
pub fn probeSelected(data: []const u8, comptime include_jpeg: bool) DecodeError!ImageInfo {
    const fmt = sniff(data) orelse return error.UnsupportedFormat;
    return switch (fmt) {
        .bmp => bmp.probe(data),
        .gif => gif.probe(data),
        .png => png.probe(data),
        .jpeg => if (include_jpeg) jpeg.probe(data) else error.UnsupportedFormat,
    };
}

/// Probe image dimensions and metadata without decoding pixels.
pub fn probe(data: []const u8) DecodeError!ImageInfo {
    return probeSelected(data, true);
}

/// Stream-decode an image row-by-row through `sink` for the selected format subset.
pub fn decodeRowsSelected(
    data: []const u8,
    scratch: *ScratchArena,
    opts: DecodeOptions,
    sink: RowSink,
    comptime include_jpeg: bool,
) DecodeError!ImageInfo {
    if (data.len == 0) return error.TruncatedData;
    const fmt = opts.format orelse (sniff(data) orelse return error.UnsupportedFormat);
    return switch (fmt) {
        .bmp => bmp.decodeRows(data, scratch, opts, sink),
        .gif => gif.decodeRows(data, scratch, opts, sink),
        .png => png.decodeRows(data, scratch, opts, sink),
        .jpeg => if (include_jpeg) jpeg.decodeRows(data, scratch, opts, sink) else error.UnsupportedFormat,
    };
}

/// Stream-decode an image row-by-row through `sink` using bounded `scratch`.
pub fn decodeRows(
    data: []const u8,
    scratch: *ScratchArena,
    opts: DecodeOptions,
    sink: RowSink,
) DecodeError!ImageInfo {
    return decodeRowsSelected(data, scratch, opts, sink, true);
}

const BufferSinkCtx = struct {
    dst: []u8,
    stride: usize,
    width: u32,
    height: u32,
    row_bytes: usize,
};

fn bufferSinkOnRow(ctx_raw: ?*anyopaque, y: u32, row_bytes: []const u8) DecodeError!void {
    const raw = ctx_raw orelse return error.CorruptData;
    const ctx: *BufferSinkCtx = @ptrCast(@alignCast(raw));
    if (y >= ctx.height or row_bytes.len != ctx.row_bytes) return error.CorruptData;
    const start = std.math.mul(usize, @as(usize, y), ctx.stride) catch return error.DestinationTooSmall;
    if (start > ctx.dst.len or row_bytes.len > ctx.dst.len - start) return error.DestinationTooSmall;
    @memcpy(ctx.dst[start .. start + row_bytes.len], row_bytes);
}

/// Decode an entire image into caller-owned destination buffer `dst`.
pub fn decode(
    data: []const u8,
    scratch: *ScratchArena,
    dst: []u8,
    opts: DecodeOptions,
) DecodeError!DecodedImage {
    if (data.len == 0) return error.TruncatedData;
    const fmt = opts.format orelse (sniff(data) orelse return error.UnsupportedFormat);

    // Probe geometry upfront so destination size/stride are validated before touching `dst`.
    const probed = switch (fmt) {
        .bmp => try bmp.probe(data),
        .gif => try gif.probe(data),
        .png => try png.probe(data),
        .jpeg => try jpeg.probe(data),
    };
    try types.validateDims(probed.width, probed.height, opts);

    const bpp = opts.pixel_format.bytesPerPixel();
    const min_stride_u64 = @as(u64, probed.width) * @as(u64, bpp);
    if (min_stride_u64 == 0 or min_stride_u64 > std.math.maxInt(u32)) {
        return error.InvalidDimensions;
    }
    const min_stride: u32 = @intCast(min_stride_u64);
    const stride: u32 = if (opts.dst_stride == 0) min_stride else opts.dst_stride;
    if (stride < min_stride) return error.DestinationTooSmall;

    const used_u64 = @as(u64, stride) * @as(u64, probed.height);
    if (used_u64 > dst.len or used_u64 > std.math.maxInt(u32)) {
        return error.DestinationTooSmall;
    }

    var sink_ctx = BufferSinkCtx{
        .dst = dst,
        .stride = stride,
        .width = probed.width,
        .height = probed.height,
        .row_bytes = min_stride,
    };
    const sink = RowSink{
        .ctx = &sink_ctx,
        .on_row = bufferSinkOnRow,
    };

    var decode_opts = opts;
    decode_opts.format = fmt;
    const info = try decodeRows(data, scratch, decode_opts, sink);

    return .{
        .width = info.width,
        .height = info.height,
        .stride = stride,
        .used_bytes = @intCast(used_u64),
        .format = info.format,
        .pixel_format = opts.pixel_format,
        .had_alpha = info.has_alpha,
    };
}
