//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RIFF/WEBP container parser supporting VP8 (lossy), VP8L (lossless),
//! VP8X (extended), ALPH (alpha plane), and ANIM/ANMF headers.

const std = @import("std");

pub const spec_max_dim: u32 = 16384;
pub const default_max_dim: u32 = 8192;

pub const Format = enum {
    vp8,
    vp8l,
};

pub const ParseError = error{
    EmptyInput,
    InvalidHeader,
    Truncated,
    InvalidChunk,
    UnsupportedVersion,
    UnsupportedFrame,
    UnsupportedAnimation,
    DimensionZero,
    DimensionTooLarge,
    MissingBitstream,
};

pub const Info = struct {
    width: u32,
    height: u32,
    format: Format,
    has_alpha: bool,
    has_animation: bool,
    has_iccp: bool,
    has_exif: bool,
    has_xmp: bool,
};

pub const ParsedContainer = struct {
    info: Info,
    bitstream: []const u8,
    alph_chunk: ?[]const u8 = null,
    iccp_chunk: ?[]const u8 = null,
    exif_chunk: ?[]const u8 = null,
    xmp_chunk: ?[]const u8 = null,
    is_extended: bool = false,
};

fn readLe16(b: []const u8) u16 {
    return std.mem.readInt(u16, b[0..2], .little);
}

fn readLe24(b: []const u8) u32 {
    return @as(u32, b[0]) | (@as(u32, b[1]) << 8) | (@as(u32, b[2]) << 16);
}

fn readLe32(b: []const u8) u32 {
    return std.mem.readInt(u32, b[0..4], .little);
}

fn eqlFourCC(a: []const u8, comptime tag: *const [4]u8) bool {
    return a.len >= 4 and std.mem.eql(u8, a[0..4], tag);
}

pub const Vp8Header = struct {
    width: u32,
    height: u32,
    version: u3,
    show_frame: bool,
    first_part_size: u32,
    horizontal_scale: u2,
    vertical_scale: u2,
};

pub fn parseVp8Header(payload: []const u8) ParseError!Vp8Header {
    if (payload.len < 10) return error.Truncated;
    const tag = readLe24(payload[0..3]);
    const is_keyframe = (tag & 1) == 0;
    if (!is_keyframe) return error.UnsupportedFrame;
    const version: u3 = @intCast((tag >> 1) & 0x7);
    if (version > 3) return error.UnsupportedVersion;
    const show_frame = ((tag >> 4) & 1) != 0;
    const first_part_size = tag >> 5;

    if (payload[3] != 0x9d or payload[4] != 0x01 or payload[5] != 0x2a) {
        return error.InvalidHeader;
    }

    const raw_w = readLe16(payload[6..8]);
    const raw_h = readLe16(payload[8..10]);
    const width: u32 = raw_w & 0x3FFF;
    const height: u32 = raw_h & 0x3FFF;
    if (width == 0 or height == 0) return error.DimensionZero;

    const min_needed = std.math.add(usize, 10, @as(usize, first_part_size)) catch return error.Truncated;
    if (min_needed > payload.len) return error.Truncated;

    return .{
        .width = width,
        .height = height,
        .version = version,
        .show_frame = show_frame,
        .first_part_size = first_part_size,
        .horizontal_scale = @intCast(raw_w >> 14),
        .vertical_scale = @intCast(raw_h >> 14),
    };
}

pub const Vp8lHeader = struct {
    width: u32,
    height: u32,
    has_alpha: bool,
};

pub fn parseVp8lHeader(payload: []const u8) ParseError!Vp8lHeader {
    if (payload.len < 5) return error.Truncated;
    if (payload[0] != 0x2f) return error.InvalidHeader;
    const bits = readLe32(payload[1..5]);
    const version = (bits >> 29) & 0x7;
    if (version != 0) return error.UnsupportedVersion;
    const width: u32 = (bits & 0x3FFF) + 1;
    const height: u32 = ((bits >> 14) & 0x3FFF) + 1;
    const has_alpha = ((bits >> 28) & 1) != 0;
    return .{
        .width = width,
        .height = height,
        .has_alpha = has_alpha,
    };
}

pub fn parse(data: []const u8) ParseError!ParsedContainer {
    if (data.len == 0) return error.EmptyInput;
    if (data.len < 20) return error.Truncated;
    if (!eqlFourCC(data[0..4], "RIFF") or !eqlFourCC(data[8..12], "WEBP")) {
        return error.InvalidHeader;
    }

    const riff_size = readLe32(data[4..8]);
    if (riff_size < 12) return error.InvalidHeader;
    const riff_end_u64: u64 = 8 + @as(u64, riff_size);
    if (riff_end_u64 > data.len) return error.Truncated;
    const riff_end: usize = @intCast(riff_end_u64);

    const first_fourcc = data[12..16];
    const first_size = readLe32(data[16..20]);
    const first_payload_end = std.math.add(usize, 20, first_size) catch return error.Truncated;
    if (first_payload_end > riff_end) return error.Truncated;
    const first_payload = data[20..first_payload_end];

    if (eqlFourCC(first_fourcc, "VP8 ")) {
        const hdr = try parseVp8Header(first_payload);
        return .{
            .info = .{
                .width = hdr.width,
                .height = hdr.height,
                .format = .vp8,
                .has_alpha = false,
                .has_animation = false,
                .has_iccp = false,
                .has_exif = false,
                .has_xmp = false,
            },
            .bitstream = first_payload,
            .is_extended = false,
        };
    }

    if (eqlFourCC(first_fourcc, "VP8L")) {
        const hdr = try parseVp8lHeader(first_payload);
        return .{
            .info = .{
                .width = hdr.width,
                .height = hdr.height,
                .format = .vp8l,
                .has_alpha = hdr.has_alpha,
                .has_animation = false,
                .has_iccp = false,
                .has_exif = false,
                .has_xmp = false,
            },
            .bitstream = first_payload,
            .is_extended = false,
        };
    }

    if (!eqlFourCC(first_fourcc, "VP8X")) {
        return error.InvalidChunk;
    }

    if (first_size != 10) return error.InvalidChunk;
    const flags = first_payload[0];
    // Bits 0, 6, 7 and bytes 1..4 are reserved and must be 0 per RFC 9649.
    if ((flags & 0xC1) != 0) return error.InvalidHeader;
    if (first_payload[1] != 0 or first_payload[2] != 0 or first_payload[3] != 0) {
        return error.InvalidHeader;
    }

    const has_animation = (flags & 0x02) != 0;
    const has_xmp = (flags & 0x04) != 0;
    const has_exif = (flags & 0x08) != 0;
    const has_alpha = (flags & 0x10) != 0;
    const has_iccp = (flags & 0x20) != 0;

    const canvas_w = readLe24(first_payload[4..7]) + 1;
    const canvas_h = readLe24(first_payload[7..10]) + 1;
    if (@as(u64, canvas_w) * @as(u64, canvas_h) > std.math.maxInt(u32)) {
        return error.DimensionTooLarge;
    }

    var alph_chunk: ?[]const u8 = null;
    var iccp_chunk: ?[]const u8 = null;
    var exif_chunk: ?[]const u8 = null;
    var xmp_chunk: ?[]const u8 = null;
    var bitstream: ?[]const u8 = null;
    var fmt: Format = .vp8;

    var pos: usize = first_payload_end + (first_size & 1);
    while (pos + 8 <= riff_end) {
        const fourcc = data[pos .. pos + 4];
        const chunk_size = readLe32(data[pos + 4 .. pos + 8]);
        const payload_start = pos + 8;
        const payload_end = std.math.add(usize, payload_start, chunk_size) catch return error.Truncated;
        if (payload_end > riff_end) return error.Truncated;
        const payload = data[payload_start..payload_end];

        if (eqlFourCC(fourcc, "ICCP")) {
            if (iccp_chunk == null) iccp_chunk = payload;
        } else if (eqlFourCC(fourcc, "EXIF")) {
            if (exif_chunk == null) exif_chunk = payload;
        } else if (eqlFourCC(fourcc, "XMP ")) {
            if (xmp_chunk == null) xmp_chunk = payload;
        } else if (eqlFourCC(fourcc, "ALPH")) {
            if (bitstream != null or alph_chunk != null) return error.InvalidChunk;
            alph_chunk = payload;
        } else if (eqlFourCC(fourcc, "VP8 ")) {
            if (bitstream != null) return error.InvalidChunk;
            const hdr = try parseVp8Header(payload);
            if (hdr.width != canvas_w or hdr.height != canvas_h) return error.InvalidHeader;
            bitstream = payload;
            fmt = .vp8;
        } else if (eqlFourCC(fourcc, "VP8L")) {
            if (bitstream != null or alph_chunk != null) return error.InvalidChunk;
            const hdr = try parseVp8lHeader(payload);
            if (hdr.width != canvas_w or hdr.height != canvas_h) return error.InvalidHeader;
            bitstream = payload;
            fmt = .vp8l;
        } else if (eqlFourCC(fourcc, "ANIM") or eqlFourCC(fourcc, "ANMF")) {
            if (!has_animation) return error.InvalidChunk;
            // Animation chunks recognized for probing; single-frame decode rejects animation.
        }

        const padded = std.math.add(usize, payload_end, chunk_size & 1) catch return error.Truncated;
        if (padded > riff_end and (chunk_size & 1) == 1) {
            // Tolerate omitted trailing pad byte at exact RIFF EOF.
            pos = riff_end;
        } else {
            pos = padded;
        }
    }

    if (has_animation) {
        return .{
            .info = .{
                .width = canvas_w,
                .height = canvas_h,
                .format = fmt,
                .has_alpha = has_alpha,
                .has_animation = true,
                .has_iccp = has_iccp,
                .has_exif = has_exif,
                .has_xmp = has_xmp,
            },
            .bitstream = bitstream orelse &.{},
            .alph_chunk = alph_chunk,
            .iccp_chunk = iccp_chunk,
            .exif_chunk = exif_chunk,
            .xmp_chunk = xmp_chunk,
            .is_extended = true,
        };
    }

    const bs = bitstream orelse return error.MissingBitstream;
    if (has_alpha and fmt == .vp8 and alph_chunk == null) {
        return error.InvalidChunk;
    }

    return .{
        .info = .{
            .width = canvas_w,
            .height = canvas_h,
            .format = fmt,
            .has_alpha = has_alpha,
            .has_animation = false,
            .has_iccp = has_iccp,
            .has_exif = has_exif,
            .has_xmp = has_xmp,
        },
        .bitstream = bs,
        .alph_chunk = alph_chunk,
        .iccp_chunk = iccp_chunk,
        .exif_chunk = exif_chunk,
        .xmp_chunk = xmp_chunk,
        .is_extended = true,
    };
}
