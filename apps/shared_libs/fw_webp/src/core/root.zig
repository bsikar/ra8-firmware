//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! First-party freestanding Zig WebP (VP8 / VP8L / VP8X / ALPH) decoder
//! with bounded caller-supplied scratch arena and zero dynamic heap allocation.

const std = @import("std");

pub const arena = @import("arena.zig");
pub const container = @import("container.zig");
pub const bit_reader = @import("bit_reader.zig");
pub const vp8l_huffman = @import("vp8l_huffman.zig");
pub const vp8l_transforms = @import("vp8l_transforms.zig");
pub const vp8l = @import("vp8l.zig");
pub const alph = @import("alph.zig");
pub const vp8_tables = @import("vp8_tables.zig");
pub const vp8_predict = @import("vp8_predict.zig");
pub const vp8_loopfilter = @import("vp8_loopfilter.zig");
pub const vp8_yuv = @import("vp8_yuv.zig");
pub const vp8 = @import("vp8.zig");

pub const ScratchArena = arena.ScratchArena;
pub const Info = container.Info;
pub const Format = container.Format;
pub const default_max_dim = container.default_max_dim;
pub const spec_max_dim = container.spec_max_dim;

pub const PixelFormat = enum {
    rgba8888,
    rgb888,

    pub fn bytesPerPixel(self: PixelFormat) u32 {
        return switch (self) {
            .rgba8888 => 4,
            .rgb888 => 3,
        };
    }
};

pub const Region = struct {
    x: u32,
    y: u32,
    width: u32,
    height: u32,
};

pub const DecodeOptions = struct {
    max_dim: u32 = default_max_dim,
    region: ?Region = null,
};

pub const DecodeError = error{
    OutputBufferTooSmall,
    InvalidStride,
    InvalidRegion,
} || container.ParseError || vp8l.Vp8lError || alph.AlphError || vp8.Vp8Error;

/// Probe a WebP container's dimensions and feature flags without decoding pixels.
pub fn probe(data: []const u8) container.ParseError!Info {
    const parsed = try container.parse(data);
    return parsed.info;
}

/// Probe a WebP container and enforce a caller-specified maximum dimension cap.
pub fn probeWithLimit(data: []const u8, max_dim: u32) container.ParseError!Info {
    const info = try probe(data);
    if (info.width > max_dim or info.height > max_dim) return error.DimensionTooLarge;
    return info;
}

/// Conservative upper-bound scratch estimate (bytes) for decoding an image
/// described by `info`. Callers can size their static/SDRAM scratch buffer
/// deterministically before decoding.
pub fn recommendedScratchBytes(info: Info) usize {
    const w: usize = info.width;
    const h: usize = info.height;
    const px = w *| h;
    return switch (info.format) {
        .vp8l => (px *| 4) +| (px / 2) +| (128 * 1024),
        .vp8 => blk: {
            const mb_w = (w +| 15) >> 4;
            const mb_h = (h +| 15) >> 4;
            const y_bytes = ((mb_w *| 16) +| 16) *| ((mb_h *| 16) +| 4);
            const uv_bytes = 2 *| (((mb_w *| 8) +| 16) *| ((mb_h *| 8) +| 4));
            const alph_bytes: usize = if (info.has_alpha) (px *| 5) +| (64 * 1024) else 0;
            break :blk y_bytes +| uv_bytes +| alph_bytes +| (32 * 1024);
        },
    };
}

/// Decode a WebP image into a caller-supplied RGBA8888 buffer using `scratch`.
pub fn decodeRgba(
    data: []const u8,
    scratch: *ScratchArena,
    out: []u8,
    out_stride: usize,
    options: DecodeOptions,
) DecodeError!Info {
    return decodeInto(data, scratch, out, out_stride, .rgba8888, options);
}

/// Decode a WebP image into a caller-supplied RGB888 buffer using `scratch`.
pub fn decodeRgb(
    data: []const u8,
    scratch: *ScratchArena,
    out: []u8,
    out_stride: usize,
    options: DecodeOptions,
) DecodeError!Info {
    return decodeInto(data, scratch, out, out_stride, .rgb888, options);
}

pub fn decodeInto(
    data: []const u8,
    scratch: *ScratchArena,
    out: []u8,
    out_stride: usize,
    pixel_format: PixelFormat,
    options: DecodeOptions,
) DecodeError!Info {
    const parsed = try container.parse(data);
    const info = parsed.info;
    if (info.has_animation) return error.UnsupportedAnimation;
    if (info.width > options.max_dim or info.height > options.max_dim) {
        return error.DimensionTooLarge;
    }

    const reg: Region = options.region orelse .{
        .x = 0,
        .y = 0,
        .width = info.width,
        .height = info.height,
    };
    if (reg.width == 0 or reg.height == 0) return error.InvalidRegion;
    if (@as(u64, reg.x) + @as(u64, reg.width) > info.width or
        @as(u64, reg.y) + @as(u64, reg.height) > info.height)
    {
        return error.InvalidRegion;
    }

    const bpp: usize = pixel_format.bytesPerPixel();
    const min_stride = std.math.mul(usize, reg.width, bpp) catch return error.InvalidStride;
    if (out_stride < min_stride) return error.InvalidStride;
    const needed = std.math.mul(usize, reg.height, out_stride) catch return error.OutputBufferTooSmall;
    if (out.len < needed) return error.OutputBufferTooSmall;

    const mark = scratch.mark();
    defer scratch.rewind(mark);

    switch (info.format) {
        .vp8l => {
            const decoded = try vp8l.decodeArgb(parsed.bitstream, scratch);
            if (decoded.width != info.width or decoded.height != info.height) {
                return error.InvalidHeader;
            }
            writeArgbRegion(decoded.pixels, info.width, reg, out, out_stride, pixel_format);
        },
        .vp8 => {
            var alpha_plane: ?[]u8 = null;
            if (parsed.alph_chunk) |ac| {
                if (pixel_format == .rgba8888) {
                    alpha_plane = try alph.decodeAlphaPlane(ac, info.width, info.height, scratch);
                } else {
                    // Still validate ALPH chunk integrity even when outputting RGB888.
                    const amark = scratch.mark();
                    _ = try alph.decodeAlphaPlane(ac, info.width, info.height, scratch);
                    scratch.rewind(amark);
                }
            }
            try vp8.decodeToRegion(
                parsed.bitstream,
                alpha_plane,
                reg.x,
                reg.y,
                reg.width,
                reg.height,
                out,
                out_stride,
                pixel_format == .rgba8888,
                scratch,
            );
        },
    }

    return info;
}

fn writeArgbRegion(
    argb: []const u32,
    full_w: u32,
    reg: Region,
    out: []u8,
    out_stride: usize,
    pixel_format: PixelFormat,
) void {
    const w_full: usize = full_w;
    for (0..reg.height) |dy| {
        const sy = @as(usize, reg.y) + dy;
        const src_row = argb[sy * w_full + reg.x .. sy * w_full + reg.x + reg.width];
        const dst_row = out[dy * out_stride ..];
        switch (pixel_format) {
            .rgba8888 => {
                for (src_row, 0..) |px, dx| {
                    const o = dx * 4;
                    dst_row[o + 0] = @truncate(px >> 16);
                    dst_row[o + 1] = @truncate(px >> 8);
                    dst_row[o + 2] = @truncate(px);
                    dst_row[o + 3] = @truncate(px >> 24);
                }
            },
            .rgb888 => {
                for (src_row, 0..) |px, dx| {
                    const o = dx * 3;
                    dst_row[o + 0] = @truncate(px >> 16);
                    dst_row[o + 1] = @truncate(px >> 8);
                    dst_row[o + 2] = @truncate(px);
                }
            },
        }
    }
}
