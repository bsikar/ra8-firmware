//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_imgdec_dims`: what a container says its geometry is, read from the
//! leading bytes without decoding anything.
//!
//! Four of the five containers keep their size at a fixed offset and get a
//! reader apiece below. JPEG is the exception: its geometry sits behind a
//! marker walk of unbounded length, so `jpeg` is the only reader here that
//! loops.

const vocab = @import("vocab.zig");
const abi = @import("types.zig");
const sniff_mod = @import("sniff.zig");

const Fault = vocab.Fault;
const Format = vocab.Format;
const Geom = abi.Geom;

const Png = struct {
    const type_off: usize = 12;
    const width_off: usize = 16;
    const min_bytes: usize = 24;
};

const Gif = struct {
    const width_off: usize = 6;
    const min_bytes: usize = 10;
};

const Bmp = struct {
    const dibsize_off: usize = 14;
    const dims_off: usize = 18;
    /// The DIB size that means 16-bit dimensions.
    const core_size: u32 = 12;
    const core_bytes: usize = 22;
    const info_bytes: usize = 26;
    const core_hgt_off: usize = 20;
    const info_hgt_off: usize = 22;
};

const Webp = struct {
    const chunk_off: usize = 12;
    const payload_off: usize = 20;
    const lossy_sz_off: usize = 6;
    const lossy_bytes: usize = 10;
    const lossless_sig: u8 = 0x2F;
    const lossless_len: usize = 5;
    const ext_wid_off: usize = 4;
    const ext_hgt_off: usize = 7;
    const ext_bytes: usize = 10;
    /// Fourteen bits, the VP8 dimension width.
    const mask_14: u32 = 0x3FFF;
    const shift_14: u5 = 14;
};

const Jpeg = struct {
    /// Marker prefix, and legal as fill before one.
    const pad: u8 = 0xFF;
    const sof_first: u8 = 0xC0;
    const sof_last: u8 = 0xCF;
    /// Huffman tables, reserved, and arithmetic conditioning all sit inside the
    /// SOFn range without being frame headers.
    const dht: u8 = 0xC4;
    const jpg: u8 = 0xC8;
    const dac: u8 = 0xCC;
    const rst_first: u8 = 0xD0;
    const rst_last: u8 = 0xD7;
    const soi: u8 = 0xD8;
    const eoi: u8 = 0xD9;
    const sos: u8 = 0xDA;
    const tem: u8 = 0x01;
    const seg_min: u32 = 2;
    const sof_hgt: usize = 3;
    const sof_min: usize = 7;
};

fn be16(bytes: []const u8, offset: usize) u32 {
    return (@as(u32, bytes[offset]) << 8) | @as(u32, bytes[offset + 1]);
}

fn be32(bytes: []const u8, offset: usize) u32 {
    return (@as(u32, bytes[offset]) << 24) | (@as(u32, bytes[offset + 1]) << 16) |
        (@as(u32, bytes[offset + 2]) << 8) | @as(u32, bytes[offset + 3]);
}

fn le16(bytes: []const u8, offset: usize) u32 {
    return @as(u32, bytes[offset]) | (@as(u32, bytes[offset + 1]) << 8);
}

fn le24(bytes: []const u8, offset: usize) u32 {
    return le16(bytes, offset) | (@as(u32, bytes[offset + 2]) << 16);
}

fn le32(bytes: []const u8, offset: usize) u32 {
    return le24(bytes, offset) | (@as(u32, bytes[offset + 3]) << 24);
}

/// A BMP height is signed: negative means top-down, and the magnitude is the
/// height either way.
fn abs32(raw: u32) u32 {
    const signed: i32 = @bitCast(raw);
    if (signed < 0) return @intCast(-@as(i64, signed));
    return raw;
}

fn fourcc(bytes: []const u8, offset: usize, tag: []const u8) bool {
    const end = offset + tag.len;
    if (bytes.len < end) return false;
    for (bytes[offset..end], tag) |got, expected| {
        if (got != expected) return false;
    }
    return true;
}

fn png(bytes: []const u8) Fault!Geom {
    if (bytes.len < Png.min_bytes) return Fault.NotSupported;
    if (!fourcc(bytes, Png.type_off, "IHDR")) return Fault.NotSupported;
    return .{
        .format = Format.png,
        .width_px = be32(bytes, Png.width_off),
        .height_px = be32(bytes, Png.width_off + 4),
    };
}

fn gif(bytes: []const u8) Fault!Geom {
    if (bytes.len < Gif.min_bytes) return Fault.NotSupported;
    return .{
        .format = Format.gif,
        .width_px = le16(bytes, Gif.width_off),
        .height_px = le16(bytes, Gif.width_off + 2),
    };
}

fn bmp(bytes: []const u8) Fault!Geom {
    if (bytes.len < Bmp.dibsize_off + 4) return Fault.NotSupported;

    if (le32(bytes, Bmp.dibsize_off) == Bmp.core_size) {
        if (bytes.len < Bmp.core_bytes) return Fault.NotSupported;
        return .{
            .format = Format.bmp,
            .width_px = le16(bytes, Bmp.dims_off),
            .height_px = le16(bytes, Bmp.core_hgt_off),
        };
    }

    if (bytes.len < Bmp.info_bytes) return Fault.NotSupported;
    return .{
        .format = Format.bmp,
        .width_px = abs32(le32(bytes, Bmp.dims_off)),
        .height_px = abs32(le32(bytes, Bmp.info_hgt_off)),
    };
}

fn webp(bytes: []const u8) Fault!Geom {
    const payload = Webp.payload_off;

    if (fourcc(bytes, Webp.chunk_off, "VP8 ")) {
        if (bytes.len < payload + Webp.lossy_bytes) return Fault.NotSupported;
        const at = payload + Webp.lossy_sz_off;
        return .{
            .format = Format.webp,
            .width_px = le16(bytes, at) & Webp.mask_14,
            .height_px = le16(bytes, at + 2) & Webp.mask_14,
        };
    }

    if (fourcc(bytes, Webp.chunk_off, "VP8L")) {
        if (bytes.len < payload + Webp.lossless_len) return Fault.NotSupported;
        if (bytes[payload] != Webp.lossless_sig) return Fault.NotSupported;
        const packed_dims = le32(bytes, payload + 1);
        return .{
            .format = Format.webp,
            .width_px = (packed_dims & Webp.mask_14) + 1,
            .height_px = ((packed_dims >> Webp.shift_14) & Webp.mask_14) + 1,
        };
    }

    if (fourcc(bytes, Webp.chunk_off, "VP8X")) {
        if (bytes.len < payload + Webp.ext_bytes) return Fault.NotSupported;
        return .{
            .format = Format.webp,
            .width_px = le24(bytes, payload + Webp.ext_wid_off) + 1,
            .height_px = le24(bytes, payload + Webp.ext_hgt_off) + 1,
        };
    }

    // Recognised container, first chunk is none of the three VP8 flavours.
    return Fault.NotSupported;
}

/// The SOFn block, minus the three markers inside its range that are not frame
/// headers.
fn isSof(marker: u8) bool {
    if (marker < Jpeg.sof_first or marker > Jpeg.sof_last) return false;
    return marker != Jpeg.dht and marker != Jpeg.jpg and marker != Jpeg.dac;
}

/// Markers that carry no length field and so no payload to skip.
fn isStandalone(marker: u8) bool {
    const restart = marker >= Jpeg.rst_first and marker <= Jpeg.rst_last;
    return restart or marker == Jpeg.soi or marker == Jpeg.eoi or marker == Jpeg.tem;
}

/// Walk markers from just past the SOI to the first frame header.
fn jpeg(bytes: []const u8) Fault!Geom {
    var at: usize = 2;

    while (bytes.len >= at + 2) {
        // Desynchronised: this is not a marker boundary.
        if (bytes[at] != Jpeg.pad) return Fault.NotSupported;

        var marker = bytes[at + 1];
        at += 2;

        // 0xFF is legal fill before a marker; skip any run of it.
        while (marker == Jpeg.pad and bytes.len >= at + 1) {
            marker = bytes[at];
            at += 1;
        }

        // Entropy data reached with no frame header.
        if (marker == Jpeg.sos) return Fault.NotSupported;

        if (isStandalone(marker)) {
            // The image ended with no frame header.
            if (marker == Jpeg.eoi) return Fault.NotSupported;
            continue;
        }

        if (bytes.len < at + 2) return Fault.NotSupported;
        const seg_len = be16(bytes, at);
        if (seg_len < Jpeg.seg_min) return Fault.NotSupported;

        if (isSof(marker)) {
            if (seg_len < Jpeg.sof_min or bytes.len < at + Jpeg.sof_min) {
                return Fault.NotSupported;
            }
            return .{
                .format = Format.jpeg,
                .height_px = be16(bytes, at + Jpeg.sof_hgt),
                .width_px = be16(bytes, at + Jpeg.sof_hgt + 2),
            };
        }

        at += seg_len;
    }

    // Ran out of bytes before any frame header.
    return Fault.NotSupported;
}

/// A container's declared geometry, sniffed then read at that container's own
/// offsets.
///
/// `Fault.InvalidSize` covers both an empty buffer and a declared dimension of
/// 0 or over `Limits.dim_max`; `Fault.NotFound` means no signature matched;
/// `Fault.NotSupported` means the container was recognised but its geometry is
/// not readable here.
pub fn dims(bytes: []const u8) Fault!Geom {
    const found = try sniff_mod.sniff(bytes);

    const geom = switch (found) {
        Format.png => try png(bytes),
        Format.jpeg => try jpeg(bytes),
        Format.webp => try webp(bytes),
        Format.gif => try gif(bytes),
        Format.bmp => try bmp(bytes),
        // No signature keys a TGA geometry read.
        else => return Fault.NotSupported,
    };

    if (geom.width_px == 0 or geom.height_px == 0) return Fault.InvalidSize;
    if (geom.width_px > vocab.Limits.dim_max or geom.height_px > vocab.Limits.dim_max) {
        return Fault.InvalidSize;
    }
    return geom;
}

// --- tests ---

const std = @import("std");
const test_sut = @This();

fn pngOf(width: u32, height: u32) [24]u8 {
    var out: [24]u8 = @splat(0);
    const sig = [_]u8{ 0x89, 'P', 'N', 'G', 0x0D, 0x0A, 0x1A, 0x0A };
    @memcpy(out[0..8], &sig);
    @memcpy(out[12..16], "IHDR");
    std.mem.writeInt(u32, out[16..20], width, .big);
    std.mem.writeInt(u32, out[20..24], height, .big);
    return out;
}

test "png geometry comes from the ihdr chunk" {
    const bytes = pngOf(640, 480);
    const geom = try test_sut.dims(&bytes);
    try std.testing.expectEqual(Format.png, geom.format);
    try std.testing.expectEqual(@as(u32, 640), geom.width_px);
    try std.testing.expectEqual(@as(u32, 480), geom.height_px);
}

test "a png whose first chunk is not ihdr is unsupported" {
    var bytes = pngOf(64, 64);
    @memcpy(bytes[12..16], "sRGB");
    try std.testing.expectError(error.NotSupported, test_sut.dims(&bytes));
}

test "a png cut inside the ihdr is unsupported, not a bad signature" {
    const bytes = pngOf(64, 64);
    try std.testing.expectError(error.NotSupported, test_sut.dims(bytes[0..23]));
}

test "a zero png dimension is a size fault" {
    const bytes = pngOf(0, 480);
    try std.testing.expectError(error.InvalidSize, test_sut.dims(&bytes));
}

test "a png past dim_max is a size fault" {
    const bytes = pngOf(16385, 16);
    try std.testing.expectError(error.InvalidSize, test_sut.dims(&bytes));
}

test "dim_max itself is accepted" {
    const bytes = pngOf(16384, 16384);
    const geom = try test_sut.dims(&bytes);
    try std.testing.expectEqual(@as(u32, 16384), geom.width_px);
}

test "gif reads the logical screen descriptor, little endian" {
    var bytes: [10]u8 = @splat(0);
    @memcpy(bytes[0..6], "GIF89a");
    std.mem.writeInt(u16, bytes[6..8], 320, .little);
    std.mem.writeInt(u16, bytes[8..10], 200, .little);
    const geom = try test_sut.dims(&bytes);
    try std.testing.expectEqual(Format.gif, geom.format);
    try std.testing.expectEqual(@as(u32, 320), geom.width_px);
    try std.testing.expectEqual(@as(u32, 200), geom.height_px);
}

test "a gif cut inside the screen descriptor is unsupported" {
    var bytes: [9]u8 = @splat(0);
    @memcpy(bytes[0..6], "GIF89a");
    bytes[6] = 4;
    bytes[8] = 4;
    try std.testing.expectError(error.NotSupported, test_sut.dims(&bytes));
}

fn bmpCore(width: u16, height: u16) [22]u8 {
    var out: [22]u8 = @splat(0);
    @memcpy(out[0..2], "BM");
    std.mem.writeInt(u32, out[14..18], 12, .little);
    std.mem.writeInt(u16, out[18..20], width, .little);
    std.mem.writeInt(u16, out[20..22], height, .little);
    return out;
}

fn bmpInfo(width: i32, height: i32) [26]u8 {
    var out: [26]u8 = @splat(0);
    @memcpy(out[0..2], "BM");
    std.mem.writeInt(u32, out[14..18], 40, .little);
    std.mem.writeInt(i32, out[18..22], width, .little);
    std.mem.writeInt(i32, out[22..26], height, .little);
    return out;
}

test "the twelve-byte bmp core header carries sixteen-bit dimensions" {
    const bytes = bmpCore(24, 18);
    const geom = try test_sut.dims(&bytes);
    try std.testing.expectEqual(Format.bmp, geom.format);
    try std.testing.expectEqual(@as(u32, 24), geom.width_px);
    try std.testing.expectEqual(@as(u32, 18), geom.height_px);
}

test "the forty-byte bmp info header carries thirty-two-bit dimensions" {
    const bytes = bmpInfo(1024, 768);
    const geom = try test_sut.dims(&bytes);
    try std.testing.expectEqual(@as(u32, 1024), geom.width_px);
    try std.testing.expectEqual(@as(u32, 768), geom.height_px);
}

test "a top-down bmp stores a negative height and keeps its magnitude" {
    const bytes = bmpInfo(1024, -768);
    const geom = try test_sut.dims(&bytes);
    try std.testing.expectEqual(@as(u32, 768), geom.height_px);
}

test "a bmp cut before the dib size is unsupported" {
    const bytes = bmpCore(4, 4);
    try std.testing.expectError(error.NotSupported, test_sut.dims(bytes[0..17]));
}

test "a bmp core header cut inside its dimensions is unsupported" {
    const bytes = bmpCore(4, 4);
    try std.testing.expectError(error.NotSupported, test_sut.dims(bytes[0..21]));
}

fn webpOf(chunk: []const u8, payload: []const u8) [40]u8 {
    var out: [40]u8 = @splat(0);
    @memcpy(out[0..4], "RIFF");
    @memcpy(out[8..12], "WEBP");
    @memcpy(out[12..16], chunk);
    @memcpy(out[20 .. 20 + payload.len], payload);
    return out;
}

test "a lossy vp8 frame header masks each dimension to fourteen bits" {
    var payload: [10]u8 = @splat(0);
    std.mem.writeInt(u16, payload[6..8], 0xC000 | 300, .little);
    std.mem.writeInt(u16, payload[8..10], 0xC000 | 200, .little);
    const bytes = webpOf("VP8 ", &payload);
    const geom = try test_sut.dims(&bytes);
    try std.testing.expectEqual(Format.webp, geom.format);
    try std.testing.expectEqual(@as(u32, 300), geom.width_px);
    try std.testing.expectEqual(@as(u32, 200), geom.height_px);
}

test "a lossless vp8l stream packs both dimensions minus one into one word" {
    var payload: [5]u8 = @splat(0);
    payload[0] = 0x2F;
    const packed_dims: u32 = (299) | (@as(u32, 199) << 14);
    std.mem.writeInt(u32, payload[1..5], packed_dims, .little);
    const bytes = webpOf("VP8L", &payload);
    const geom = try test_sut.dims(&bytes);
    try std.testing.expectEqual(@as(u32, 300), geom.width_px);
    try std.testing.expectEqual(@as(u32, 200), geom.height_px);
}

test "a vp8l chunk without its signature byte is unsupported" {
    var payload: [5]u8 = @splat(0);
    payload[0] = 0x30;
    const bytes = webpOf("VP8L", &payload);
    try std.testing.expectError(error.NotSupported, test_sut.dims(&bytes));
}

test "an extended vp8x canvas stores three bytes per dimension, minus one" {
    var payload: [10]u8 = @splat(0);
    payload[4] = 0x0F;
    payload[5] = 0x27;
    payload[7] = 0x1F;
    const bytes = webpOf("VP8X", &payload);
    const geom = try test_sut.dims(&bytes);
    try std.testing.expectEqual(@as(u32, 10000), geom.width_px);
    try std.testing.expectEqual(@as(u32, 32), geom.height_px);
}

test "a webp whose first chunk is no vp8 flavour is unsupported" {
    const bytes = webpOf("ICCP", &@as([10]u8, @splat(0)));
    try std.testing.expectError(error.NotSupported, test_sut.dims(&bytes));
}

fn jpegSof(marker: u8, height: u16, width: u16) [13]u8 {
    var out: [13]u8 = @splat(0);
    out[0] = 0xFF;
    out[1] = 0xD8;
    out[2] = 0xFF;
    out[3] = marker;
    std.mem.writeInt(u16, out[4..6], 11, .big);
    out[6] = 8;
    std.mem.writeInt(u16, out[7..9], height, .big);
    std.mem.writeInt(u16, out[9..11], width, .big);
    return out;
}

test "the marker walk finds a baseline sof0" {
    const bytes = jpegSof(0xC0, 480, 640);
    const geom = try test_sut.dims(&bytes);
    try std.testing.expectEqual(Format.jpeg, geom.format);
    try std.testing.expectEqual(@as(u32, 640), geom.width_px);
    try std.testing.expectEqual(@as(u32, 480), geom.height_px);
}

test "a progressive sof2 is a frame header too" {
    const bytes = jpegSof(0xC2, 64, 128);
    const geom = try test_sut.dims(&bytes);
    try std.testing.expectEqual(@as(u32, 128), geom.width_px);
}

test "dht, jpg and dac sit in the sofn range without being frame headers" {
    for ([_]u8{ 0xC4, 0xC8, 0xCC }) |marker| {
        const bytes = jpegSof(marker, 64, 128);
        try std.testing.expectError(error.NotSupported, test_sut.dims(&bytes));
    }
}

test "a segment before the frame header is skipped by its length" {
    // SOI, APP0 of length 6, then an SOF0.
    var bytes: [21]u8 = @splat(0);
    bytes[0] = 0xFF;
    bytes[1] = 0xD8;
    bytes[2] = 0xFF;
    bytes[3] = 0xE0;
    std.mem.writeInt(u16, bytes[4..6], 6, .big);
    bytes[10] = 0xFF;
    bytes[11] = 0xC0;
    std.mem.writeInt(u16, bytes[12..14], 11, .big);
    bytes[14] = 8;
    std.mem.writeInt(u16, bytes[15..17], 100, .big);
    std.mem.writeInt(u16, bytes[17..19], 200, .big);
    const geom = try test_sut.dims(&bytes);
    try std.testing.expectEqual(@as(u32, 200), geom.width_px);
    try std.testing.expectEqual(@as(u32, 100), geom.height_px);
}

test "a run of 0xff before a marker is legal fill" {
    var bytes: [15]u8 = @splat(0);
    bytes[0] = 0xFF;
    bytes[1] = 0xD8;
    bytes[2] = 0xFF;
    bytes[3] = 0xFF;
    bytes[4] = 0xFF;
    bytes[5] = 0xC0;
    std.mem.writeInt(u16, bytes[6..8], 11, .big);
    bytes[8] = 8;
    std.mem.writeInt(u16, bytes[9..11], 24, .big);
    std.mem.writeInt(u16, bytes[11..13], 32, .big);
    const geom = try test_sut.dims(&bytes);
    try std.testing.expectEqual(@as(u32, 32), geom.width_px);
    try std.testing.expectEqual(@as(u32, 24), geom.height_px);
}

test "reaching the scan with no frame header is unsupported" {
    const bytes = [_]u8{ 0xFF, 0xD8, 0xFF, 0xDA, 0x00, 0x0C };
    try std.testing.expectError(error.NotSupported, test_sut.dims(&bytes));
}

test "reaching the end of image with no frame header is unsupported" {
    const bytes = [_]u8{ 0xFF, 0xD8, 0xFF, 0xD9 };
    try std.testing.expectError(error.NotSupported, test_sut.dims(&bytes));
}

test "a restart marker is standalone and carries no length to skip" {
    var bytes: [15]u8 = @splat(0);
    bytes[0] = 0xFF;
    bytes[1] = 0xD8;
    bytes[2] = 0xFF;
    bytes[3] = 0xD0;
    bytes[4] = 0xFF;
    bytes[5] = 0xC0;
    std.mem.writeInt(u16, bytes[6..8], 11, .big);
    bytes[8] = 8;
    std.mem.writeInt(u16, bytes[9..11], 10, .big);
    std.mem.writeInt(u16, bytes[11..13], 20, .big);
    const geom = try test_sut.dims(&bytes);
    try std.testing.expectEqual(@as(u32, 20), geom.width_px);
}

test "a desynchronised byte where a marker should be is unsupported" {
    // SOI, then an APP0 of length 4, then a byte that is not a marker prefix.
    const bytes = [_]u8{ 0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x04, 0x00, 0x00, 0x00, 0xC0 };
    try std.testing.expectError(error.NotSupported, test_sut.dims(&bytes));
}

test "a segment length below two is malformed" {
    const bytes = [_]u8{ 0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x01 };
    try std.testing.expectError(error.NotSupported, test_sut.dims(&bytes));
}

test "an sof segment too short to hold a size is unsupported" {
    var bytes = jpegSof(0xC0, 64, 64);
    std.mem.writeInt(u16, bytes[4..6], 6, .big);
    try std.testing.expectError(error.NotSupported, test_sut.dims(&bytes));
}

test "an sof truncated by the buffer is unsupported" {
    const bytes = jpegSof(0xC0, 64, 64);
    try std.testing.expectError(error.NotSupported, test_sut.dims(bytes[0..10]));
}

test "running out of bytes before any frame header is unsupported" {
    const bytes = [_]u8{ 0xFF, 0xD8, 0xFF };
    try std.testing.expectError(error.NotSupported, test_sut.dims(&bytes));
}

test "unrecognised bytes are not found, which is not the same as unsupported" {
    try std.testing.expectError(error.NotFound, test_sut.dims(&[_]u8{ 1, 2, 3, 4 }));
}

test "an empty buffer is a size fault" {
    try std.testing.expectError(error.InvalidSize, test_sut.dims(&[_]u8{}));
}

test "tga is sniffable by nothing, so it never reaches a reader" {
    const tga: [18]u8 = @splat(0);
    try std.testing.expectError(error.NotFound, test_sut.dims(&tga));
}
