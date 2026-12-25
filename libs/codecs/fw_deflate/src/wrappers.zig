//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap RFC 1950 (zlib) and RFC 1952 (gzip) container wrappers over
//! first-party `inflate`, `deflate`, `crc32`, and `adler32`.

const std = @import("std");
const adler32 = @import("adler32.zig");
const crc32 = @import("crc32.zig");
const deflate = @import("deflate.zig");
const inflate = @import("inflate.zig");

pub const ZlibError = inflate.InflateError || error{
    InvalidZlibHeader,
    PresetDictionaryUnsupported,
    Adler32Mismatch,
};

pub const GzipError = inflate.InflateError || error{
    InvalidGzipHeader,
    HeaderCrcMismatch,
    Crc32Mismatch,
    SizeMismatch,
};

pub const GzipHeaderInfo = struct {
    payload_offset: usize,
    mtime: u32,
    xfl: u8,
    os: u8,
    flags: u8,
};

/// Compress `src` into an RFC 1950 zlib stream (2-byte header + raw DEFLATE + 4-byte BE Adler-32).
pub fn zlibCompressWith(
    deflater: *deflate.Deflater,
    src: []const u8,
    dst: []u8,
    opts: deflate.Options,
) deflate.DeflateError!usize {
    if (dst.len < 6) return error.OutputTooSmall;

    const cmf: u8 = 0x78; // CINFO=7 (32K window), CM=8 (DEFLATE)
    const flevel: u8 = switch (opts.level) {
        .store => 0,
        .fast => 1,
        .default => 2,
        .best => 3,
    };
    const flg_base: u16 = (@as(u16, cmf) << 8) | (@as(u16, flevel) << 6);
    const fcheck: u8 = @intCast((31 - (flg_base % 31)) % 31);
    const flg: u8 = (flevel << 6) | fcheck;

    dst[0] = cmf;
    dst[1] = flg;

    const body_len = try deflater.compress(src, dst[2 .. dst.len - 4], opts);
    if (body_len > dst.len - 6) return error.OutputTooSmall;
    const trailer_off = 2 + body_len;
    std.mem.writeInt(u32, dst[trailer_off..][0..4], adler32.checksum(src), .big);
    return trailer_off + 4;
}

/// Decompress an RFC 1950 zlib stream and verify its Adler-32 trailer.
pub fn zlibDecompressWith(
    inflater: *inflate.Inflater,
    src: []const u8,
    dst: []u8,
) ZlibError!inflate.SliceResult {
    if (src.len < 6) return error.UnexpectedEof;
    const cmf = src[0];
    const flg = src[1];
    const cm = cmf & 0x0F;
    const cinfo = cmf >> 4;
    if (cm != 8 or cinfo > 7) return error.InvalidZlibHeader;
    if (((@as(u16, cmf) << 8) | @as(u16, flg)) % 31 != 0) return error.InvalidZlibHeader;
    if ((flg & 0x20) != 0) return error.PresetDictionaryUnsupported;

    const res = try inflate.inflateSliceWith(inflater, src[2..], dst);
    if (res.consumed > src.len - 2) return error.UnexpectedEof;
    const trailer_off = 2 + res.consumed;
    if (src.len - trailer_off < 4) return error.UnexpectedEof;

    const expected = std.mem.readInt(u32, src[trailer_off..][0..4], .big);
    const actual = adler32.checksum(dst[0..res.written]);
    if (actual != expected) return error.Adler32Mismatch;

    return .{ .consumed = trailer_off + 4, .written = res.written };
}

/// Parse and validate an RFC 1952 gzip header (supporting FEXTRA, FNAME, FCOMMENT, FHCRC).
pub fn parseGzipHeader(src: []const u8) GzipError!GzipHeaderInfo {
    if (src.len < 10) return error.UnexpectedEof;
    if (src[0] != 0x1F or src[1] != 0x8B or src[2] != 0x08) {
        return error.InvalidGzipHeader;
    }
    const flg = src[3];
    if ((flg & 0xE0) != 0) return error.InvalidGzipHeader; // Reserved bits must be zero.

    const mtime = std.mem.readInt(u32, src[4..8], .little);
    const xfl = src[8];
    const os = src[9];
    var pos: usize = 10;

    // FEXTRA
    if ((flg & 0x04) != 0) {
        if (src.len - pos < 2) return error.UnexpectedEof;
        const xlen = std.mem.readInt(u16, src[pos..][0..2], .little);
        pos += 2;
        if (src.len - pos < xlen) return error.UnexpectedEof;
        pos += xlen;
    }

    // FNAME (zero-terminated)
    if ((flg & 0x08) != 0) {
        while (pos < src.len and src[pos] != 0) : (pos += 1) {}
        if (pos >= src.len) return error.UnexpectedEof;
        pos += 1;
    }

    // FCOMMENT (zero-terminated)
    if ((flg & 0x10) != 0) {
        while (pos < src.len and src[pos] != 0) : (pos += 1) {}
        if (pos >= src.len) return error.UnexpectedEof;
        pos += 1;
    }

    // FHCRC (lower 16 bits of CRC32 over header bytes up to this field)
    if ((flg & 0x02) != 0) {
        if (src.len - pos < 2) return error.UnexpectedEof;
        const expected_hcrc = std.mem.readInt(u16, src[pos..][0..2], .little);
        const actual_hcrc: u16 = @truncate(crc32.checksum(src[0..pos]));
        if (actual_hcrc != expected_hcrc) return error.HeaderCrcMismatch;
        pos += 2;
    }

    return .{
        .payload_offset = pos,
        .mtime = mtime,
        .xfl = xfl,
        .os = os,
        .flags = flg,
    };
}

/// Compress `src` into an RFC 1952 gzip member (10-byte header + raw DEFLATE + CRC32 + ISIZE).
pub fn gzipCompressWith(
    deflater: *deflate.Deflater,
    src: []const u8,
    dst: []u8,
    opts: deflate.Options,
) deflate.DeflateError!usize {
    if (dst.len < 18) return error.OutputTooSmall;

    const xfl: u8 = switch (opts.level) {
        .best => 2,
        .fast, .store => 4,
        .default => 0,
    };
    const header = [10]u8{ 0x1F, 0x8B, 0x08, 0x00, 0x00, 0x00, 0x00, 0x00, xfl, 0xFF };
    @memcpy(dst[0..10], &header);

    const body_len = try deflater.compress(src, dst[10 .. dst.len - 8], opts);
    if (body_len > dst.len - 18) return error.OutputTooSmall;
    const trailer_off = 10 + body_len;
    std.mem.writeInt(u32, dst[trailer_off..][0..4], crc32.checksum(src), .little);
    std.mem.writeInt(u32, dst[trailer_off + 4 ..][0..4], @truncate(src.len), .little);
    return trailer_off + 8;
}

/// Decompress a single RFC 1952 gzip member and verify its CRC32 and ISIZE trailer.
pub fn gzipDecompressWith(
    inflater: *inflate.Inflater,
    src: []const u8,
    dst: []u8,
) GzipError!inflate.SliceResult {
    const hdr = try parseGzipHeader(src);
    if (hdr.payload_offset > src.len or src.len - hdr.payload_offset < 8) return error.UnexpectedEof;

    const res = try inflate.inflateSliceWith(inflater, src[hdr.payload_offset..], dst);
    if (res.consumed > src.len - hdr.payload_offset) return error.UnexpectedEof;
    const trailer_off = hdr.payload_offset + res.consumed;
    if (src.len - trailer_off < 8) return error.UnexpectedEof;

    const expected_crc = std.mem.readInt(u32, src[trailer_off..][0..4], .little);
    const expected_isize = std.mem.readInt(u32, src[trailer_off + 4 ..][0..4], .little);
    const actual_crc = crc32.checksum(dst[0..res.written]);
    const actual_isize: u32 = @truncate(res.written);

    if (actual_crc != expected_crc) return error.Crc32Mismatch;
    if (actual_isize != expected_isize) return error.SizeMismatch;

    return .{ .consumed = trailer_off + 8, .written = res.written };
}

test "parseGzipHeader and wrappers reject truncated FEXTRA, FHCRC, and trailers cleanly" {
    const testing = std.testing;
    const trunc_xlen = [_]u8{ 0x1F, 0x8B, 0x08, 0x04, 0, 0, 0, 0, 0, 0, 0x01 };
    try testing.expectError(error.UnexpectedEof, parseGzipHeader(&trunc_xlen));

    const huge_xlen = [_]u8{ 0x1F, 0x8B, 0x08, 0x04, 0, 0, 0, 0, 0, 0, 0xFF, 0xFF, 0xAA };
    try testing.expectError(error.UnexpectedEof, parseGzipHeader(&huge_xlen));

    const trunc_hcrc = [_]u8{ 0x1F, 0x8B, 0x08, 0x02, 0, 0, 0, 0, 0, 0, 0x42 };
    try testing.expectError(error.UnexpectedEof, parseGzipHeader(&trunc_hcrc));

    var inf: inflate.Inflater = .{};
    var out: [16]u8 = undefined;
    const short_gz = [_]u8{ 0x1F, 0x8B, 0x08, 0x00, 0, 0, 0, 0, 0, 0, 0x03, 0x00, 0, 0, 0 };
    try testing.expectError(error.UnexpectedEof, gzipDecompressWith(&inf, &short_gz, &out));

    const short_z = [_]u8{ 0x78, 0x9C, 0x03, 0x00, 0x00, 0x00 };
    try testing.expectError(error.UnexpectedEof, zlibDecompressWith(&inf, &short_z, &out));
}
