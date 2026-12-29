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

test {
    _ = types;
    _ = scratch_mod;
    _ = pixel;
    _ = inflate;
    _ = jpeg_idct;
}

const imgdec = @This();
const fixtures = @import("fixtures");

// ---- Inlined from tests/codec/inflate.zig ----

fn inflate_adler32(bytes: []const u8) u32 {
    var s1: u32 = 1;
    var s2: u32 = 0;
    for (bytes) |b| {
        s1 = (s1 + b) % 65521;
        s2 = (s2 + s1) % 65521;
    }
    return (s2 << 16) | s1;
}

fn buildZlibStored(payload: []const u8, out: []u8) usize {
    var p: usize = 0;
    out[p] = 0x78;
    out[p + 1] = 0x01;
    p += 2;
    // BFINAL=1, BTYPE=00
    out[p] = 0x01;
    p += 1;
    const len: u16 = @intCast(payload.len);
    const nlen: u16 = ~len;
    out[p] = @truncate(len);
    out[p + 1] = @truncate(len >> 8);
    out[p + 2] = @truncate(nlen);
    out[p + 3] = @truncate(nlen >> 8);
    p += 4;
    @memcpy(out[p .. p + payload.len], payload);
    p += payload.len;
    const chk = inflate_adler32(payload);
    out[p] = @truncate(chk >> 24);
    out[p + 1] = @truncate(chk >> 16);
    out[p + 2] = @truncate(chk >> 8);
    out[p + 3] = @truncate(chk);
    p += 4;
    return p;
}

test "inflate stored zlib block and Adler-32 check" {
    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    const msg = "Hello freestanding Zig RFC 1950/1951 stored block!";
    var zbuf: [128]u8 = undefined;
    const zlen = buildZlibStored(msg, &zbuf);

    var out: [128]u8 = undefined;
    const n = try inflate.decompressZlib(zbuf[0..zlen], &scratch, &out, true);
    try std.testing.expectEqualSlices(u8, msg, out[0..n]);

    // Corrupt Adler-32 fails when verify_adler32=true, succeeds when false.
    zbuf[zlen - 1] ^= 0x01;
    try std.testing.expectError(error.CorruptData, inflate.decompressZlib(zbuf[0..zlen], &scratch, &out, true));
    const n2 = try inflate.decompressZlib(zbuf[0..zlen], &scratch, &out, false);
    try std.testing.expectEqualSlices(u8, msg, out[0..n2]);
}

test "inflate dynamic Huffman zlib fixture (whole and 1-byte chunk streaming)" {
    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    var out: [1024]u8 = undefined;
    const n = try inflate.decompressZlib(&fixtures.zlib_dynamic_compressed, &scratch, &out, true);
    try std.testing.expectEqualSlices(u8, &fixtures.zlib_dynamic_expected, out[0..n]);

    // Stream 1 byte at a time through ChunkSource to stress chunk boundaries.
    const OneByteSource = struct {
        data: []const u8,
        idx: usize = 0,
        fn nextFn(ctx: ?*anyopaque) imgdec.DecodeError!?[]const u8 {
            const self: *@This() = @ptrCast(@alignCast(ctx.?));
            if (self.idx >= self.data.len) return null;
            const s = self.data[self.idx .. self.idx + 1];
            self.idx += 1;
            return s;
        }
    };

    var src_ctx = OneByteSource{ .data = &fixtures.zlib_dynamic_compressed };
    const m = scratch.mark();
    defer scratch.rewind(m);
    const inf = try inflate.Inflater.initZlib(
        &scratch,
        .{ .ctx = &src_ctx, .next_chunk = OneByteSource.nextFn },
        true,
    );

    var out2: [1024]u8 = undefined;
    var pos: usize = 0;
    while (true) {
        // Pull odd small output sizes (7 bytes at a time).
        const want = @min(@as(usize, 7), out2.len - pos);
        const got = try inf.read(out2[pos .. pos + want]);
        if (got == 0) break;
        pos += got;
    }
    try std.testing.expectEqualSlices(u8, &fixtures.zlib_dynamic_expected, out2[0..pos]);
}

test "inflate fixed Huffman with overlapping RLE backreference" {
    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    // Raw DEFLATE fixed Huffman:
    // BFINAL=1 (1), BTYPE=01 (01) -> bits: 1, 1, 0 (LSB first)
    // Literal 'A' (65): fixed code 65+48=113 (0b01110001, 8 bits MSB-first)
    // Length 10 (sym 264 -> code 0b0001000, 7 bits MSB-first, 0 extra)
    // Distance 1 (sym 0 -> code 0b00000, 5 bits MSB-first, 0 extra)
    // EOB (sym 256 -> code 0b0000000, 7 bits MSB-first)
    // Pack LSB-first:
    // 1, 1, 0 | 0,1,1,1,0,0,0,1 | 0,0,0,1,0,0,0 | 0,0,0,0,0 | 0,0,0,0,0,0,0
    var bits: u64 = 0;
    var nbits: u6 = 0;
    const push = struct {
        fn lsb(b: *u64, n: *u6, val: u32, count: u5) void {
            b.* |= @as(u64, val) << n.*;
            n.* += count;
        }
        fn msb(b: *u64, n: *u6, val: u32, count: u5) void {
            var i: u5 = count;
            while (i > 0) {
                i -= 1;
                const bit: u32 = (val >> i) & 1;
                lsb(b, n, bit, 1);
            }
        }
    };
    push.lsb(&bits, &nbits, 1, 1); // BFINAL=1
    push.lsb(&bits, &nbits, 1, 2); // BTYPE=1 (fixed)
    push.msb(&bits, &nbits, 65 + 48, 8); // 'A'
    push.msb(&bits, &nbits, 264 - 256, 7); // len=10
    push.msb(&bits, &nbits, 0, 5); // dist=1
    push.msb(&bits, &nbits, 0, 7); // EOB

    const byte_len = (nbits + 7) / 8;
    var raw: [8]u8 = @splat(0);
    for (0..byte_len) |i| {
        raw[i] = @truncate(bits >> @intCast(i * 8));
    }

    var slice_src = inflate.SliceSource{ .data = raw[0..byte_len] };
    const m = scratch.mark();
    defer scratch.rewind(m);
    const inf = try inflate.Inflater.initRaw(&scratch, slice_src.source());
    var out: [32]u8 = undefined;
    const got = try inf.read(&out);
    try std.testing.expectEqual(@as(usize, 11), got);
    try std.testing.expectEqualSlices(u8, "AAAAAAAAAAA", out[0..got]);
    try std.testing.expectEqual(@as(usize, 0), try inf.read(&out));
}

test "inflate rejects corrupt headers, bad BTYPE, bad NLEN, truncated stream, and tiny scratch" {
    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);
    var out: [64]u8 = undefined;

    // Bad zlib checksum (CMF/FLG % 31 != 0)
    try std.testing.expectError(error.CorruptData, inflate.decompressZlib(&.{ 0x78, 0x00 }, &scratch, &out, true));
    // Preset dictionary FDICT=1
    try std.testing.expectError(error.UnsupportedFormat, inflate.decompressZlib(&.{ 0x78, 0xBB }, &scratch, &out, true));
    // Invalid BTYPE=3
    try std.testing.expectError(error.CorruptData, inflate.decompressZlib(&.{ 0x78, 0x01, 0x07 }, &scratch, &out, true));
    // Stored block with bad NLEN
    try std.testing.expectError(error.CorruptData, inflate.decompressZlib(&.{ 0x78, 0x01, 0x01, 0x02, 0x00, 0x00, 0x00, 'a', 'b' }, &scratch, &out, true));
    // Truncated stream
    try std.testing.expectError(error.TruncatedData, inflate.decompressZlib(&.{0x78}, &scratch, &out, true));
    // Insufficient scratch (< sizeof(Inflater))
    var tiny_buf: [64]u8 = undefined;
    var tiny = ScratchArena.init(&tiny_buf);
    try std.testing.expectError(error.OutOfScratch, inflate.decompressZlib(&fixtures.zlib_dynamic_compressed, &tiny, &out, true));
}

// ---- Inlined from tests/codec/bmp.zig ----

fn writeU16LE(buf: []u8, off: usize, v: u16) void {
    buf[off] = @truncate(v);
    buf[off + 1] = @truncate(v >> 8);
}

fn writeU32LE(buf: []u8, off: usize, v: u32) void {
    buf[off] = @truncate(v);
    buf[off + 1] = @truncate(v >> 8);
    buf[off + 2] = @truncate(v >> 16);
    buf[off + 3] = @truncate(v >> 24);
}

fn writeI32LE(buf: []u8, off: usize, v: i32) void {
    writeU32LE(buf, off, @bitCast(v));
}

fn makeBmp24(w: u32, h: u32, top_down: bool, rgb: []const u8, out: []u8) usize {
    const row_stride = ((w * 3 + 3) / 4) * 4;
    const pixel_off: u32 = 54;
    const total = pixel_off + row_stride * h;
    @memset(out[0..total], 0);
    out[0] = 'B';
    out[1] = 'M';
    writeU32LE(out, 2, total);
    writeU32LE(out, 10, pixel_off);
    writeU32LE(out, 14, 40);
    writeI32LE(out, 18, @intCast(w));
    writeI32LE(out, 22, if (top_down) -@as(i32, @intCast(h)) else @as(i32, @intCast(h)));
    writeU16LE(out, 26, 1);
    writeU16LE(out, 28, 24);
    writeU32LE(out, 30, 0);

    for (0..h) |y| {
        const file_y = if (top_down) y else (h - 1 - y);
        const dst_row = out[pixel_off + file_y * row_stride ..];
        for (0..w) |x| {
            const src_i = (y * w + x) * 3;
            dst_row[x * 3 + 0] = rgb[src_i + 2]; // B
            dst_row[x * 3 + 1] = rgb[src_i + 1]; // G
            dst_row[x * 3 + 2] = rgb[src_i + 0]; // R
        }
    }
    return total;
}

test "BMP 24bpp bottom-up and top-down across all 4 pixel formats + padded stride" {
    const rgb = [_]u8{
        255, 0,  0,  0,   255, 0,   0,   0,   255,
        10,  20, 30, 200, 150, 100, 255, 255, 255,
    };
    var file_bu: [256]u8 = undefined;
    var file_td: [256]u8 = undefined;
    const len_bu = makeBmp24(3, 2, false, &rgb, &file_bu);
    const len_td = makeBmp24(3, 2, true, &rgb, &file_td);

    var scratch_buf: [4096]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    for ([_][]const u8{ file_bu[0..len_bu], file_td[0..len_td] }) |bmp_bytes| {
        try std.testing.expectEqual(@as(?imgdec.Format, .bmp), imgdec.sniff(bmp_bytes));
        const info = try imgdec.probe(bmp_bytes);
        try std.testing.expectEqual(@as(u32, 3), info.width);
        try std.testing.expectEqual(@as(u32, 2), info.height);
        try std.testing.expect(!info.has_alpha);

        // RGB888 tightly packed
        var dst_rgb: [18]u8 = undefined;
        const res = try imgdec.decode(bmp_bytes, &scratch, &dst_rgb, .{ .pixel_format = .rgb888 });
        try std.testing.expectEqual(@as(u32, 9), res.stride);
        try std.testing.expectEqual(@as(u32, 18), res.used_bytes);
        try std.testing.expectEqualSlices(u8, &rgb, &dst_rgb);

        // RGBA8888 with padded stride (16 bytes/row instead of 12)
        var dst_rgba: [32]u8 = @splat(0xAA);
        const res_a = try imgdec.decode(bmp_bytes, &scratch, &dst_rgba, .{
            .pixel_format = .rgba8888,
            .dst_stride = 16,
        });
        try std.testing.expectEqual(@as(u32, 16), res_a.stride);
        try std.testing.expectEqual(@as(u32, 255), dst_rgba[0]);
        try std.testing.expectEqual(@as(u32, 255), dst_rgba[3]);
        // Padding bytes untouched
        try std.testing.expectEqual(@as(u8, 0xAA), dst_rgba[12]);
        try std.testing.expectEqual(@as(u8, 10), dst_rgba[16]);

        // Gray8 matches stb_image integer luma
        var dst_g: [6]u8 = undefined;
        _ = try imgdec.decode(bmp_bytes, &scratch, &dst_g, .{ .pixel_format = .gray8 });
        try std.testing.expectEqual(imgdec.pixel.rgbToGray8(255, 0, 0), dst_g[0]);
        try std.testing.expectEqual(imgdec.pixel.rgbToGray8(0, 255, 0), dst_g[1]);
        try std.testing.expectEqual(imgdec.pixel.rgbToGray8(255, 255, 255), dst_g[5]);

        // RGB565 little-endian
        var dst_565: [12]u8 = undefined;
        _ = try imgdec.decode(bmp_bytes, &scratch, &dst_565, .{ .pixel_format = .rgb565 });
        const red565 = @as(u16, dst_565[0]) | (@as(u16, dst_565[1]) << 8);
        const green565 = @as(u16, dst_565[2]) | (@as(u16, dst_565[3]) << 8);
        const blue565 = @as(u16, dst_565[4]) | (@as(u16, dst_565[5]) << 8);
        try std.testing.expectEqual(@as(u16, 0xF800), red565);
        try std.testing.expectEqual(@as(u16, 0x07E0), green565);
        try std.testing.expectEqual(@as(u16, 0x001F), blue565);
    }
}

test "BMP 1bpp, 4bpp, 8bpp paletted and OS/2 BITMAPCOREHEADER" {
    var scratch_buf: [4096]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    // 1bpp 4x1 top-down: pixels = [1, 0, 1, 0] -> byte 0xA0
    var b1: [128]u8 = @splat(0);
    b1[0] = 'B';
    b1[1] = 'M';
    writeU32LE(&b1, 2, 66);
    writeU32LE(&b1, 10, 62); // 14 + 40 + 2*4
    writeU32LE(&b1, 14, 40);
    writeI32LE(&b1, 18, 4);
    writeI32LE(&b1, 22, -1);
    writeU16LE(&b1, 26, 1);
    writeU16LE(&b1, 28, 1);
    // Palette: [0] = blue (255,0,0 in BGR), [1] = red (0,0,255 in BGR)
    b1[54] = 255;
    b1[60] = 255;
    b1[62] = 0xA0;

    var dst: [16]u8 = undefined;
    _ = try imgdec.decode(b1[0..66], &scratch, &dst, .{ .pixel_format = .rgba8888 });
    try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 255, 0, 0, 255, 255, 255, 0, 0, 255, 0, 0, 255, 255 }, &dst);

    // OS/2 BITMAPCOREHEADER (12 bytes) 2x1 8bpp with 3-byte BGR palette
    var core: [128]u8 = @splat(0);
    core[0] = 'B';
    core[1] = 'M';
    const pal_off: usize = 14 + 12;
    const px_off: u32 = @intCast(pal_off + 2 * 3);
    writeU32LE(&core, 2, px_off + 4);
    writeU32LE(&core, 10, px_off);
    writeU32LE(&core, 14, 12);
    writeU16LE(&core, 18, 2);
    writeU16LE(&core, 20, 1);
    writeU16LE(&core, 22, 1);
    writeU16LE(&core, 24, 8);
    // Entry 0: BGR=(10,20,30), Entry 1: BGR=(40,50,60)
    core[pal_off + 0] = 10;
    core[pal_off + 1] = 20;
    core[pal_off + 2] = 30;
    core[pal_off + 3] = 40;
    core[pal_off + 4] = 50;
    core[pal_off + 5] = 60;
    core[px_off + 0] = 1;
    core[px_off + 1] = 0;

    var dst2: [6]u8 = undefined;
    _ = try imgdec.decode(core[0 .. px_off + 4], &scratch, &dst2, .{ .pixel_format = .rgb888 });
    try std.testing.expectEqualSlices(u8, &.{ 60, 50, 40, 30, 20, 10 }, &dst2);
}

test "BMP 16bpp BI_BITFIELDS (RGB565) and 32bpp BI_RGB alpha detection" {
    var scratch_buf: [4096]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    // 16bpp BI_BITFIELDS RGB565 2x1 top-down
    var bf: [128]u8 = @splat(0);
    bf[0] = 'B';
    bf[1] = 'M';
    writeU32LE(&bf, 2, 70);
    writeU32LE(&bf, 10, 66); // 14 + 40 + 12
    writeU32LE(&bf, 14, 40);
    writeI32LE(&bf, 18, 2);
    writeI32LE(&bf, 22, -1);
    writeU16LE(&bf, 26, 1);
    writeU16LE(&bf, 28, 16);
    writeU32LE(&bf, 30, 3); // BI_BITFIELDS
    writeU32LE(&bf, 54, 0xF800);
    writeU32LE(&bf, 58, 0x07E0);
    writeU32LE(&bf, 62, 0x001F);
    writeU16LE(&bf, 66, 0xF800); // pure red
    writeU16LE(&bf, 68, 0x07E0); // pure green

    var dst: [6]u8 = undefined;
    _ = try imgdec.decode(bf[0..70], &scratch, &dst, .{ .pixel_format = .rgb888 });
    try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 0, 255, 0 }, &dst);

    // 32bpp BI_RGB: all-zero alpha -> opaque 255 & had_alpha=false
    var b32: [64]u8 = @splat(0);
    b32[0] = 'B';
    b32[1] = 'M';
    writeU32LE(&b32, 2, 62);
    writeU32LE(&b32, 10, 54);
    writeU32LE(&b32, 14, 40);
    writeI32LE(&b32, 18, 2);
    writeI32LE(&b32, 22, -1);
    writeU16LE(&b32, 26, 1);
    writeU16LE(&b32, 28, 32);
    b32[54] = 10;
    b32[55] = 20;
    b32[56] = 30;
    b32[57] = 0;
    b32[58] = 40;
    b32[59] = 50;
    b32[60] = 60;
    b32[61] = 0;

    var dst32: [8]u8 = undefined;
    const r1 = try imgdec.decode(b32[0..62], &scratch, &dst32, .{ .pixel_format = .rgba8888 });
    try std.testing.expect(!r1.had_alpha);
    try std.testing.expectEqualSlices(u8, &.{ 30, 20, 10, 255, 60, 50, 40, 255 }, &dst32);

    // Non-zero alpha on pixel 1 -> had_alpha=true and alpha preserved
    b32[61] = 128;
    const r2 = try imgdec.decode(b32[0..62], &scratch, &dst32, .{ .pixel_format = .rgba8888 });
    try std.testing.expect(r2.had_alpha);
    try std.testing.expectEqualSlices(u8, &.{ 30, 20, 10, 0, 60, 50, 40, 128 }, &dst32);
}

test "BMP RLE8 and RLE4 decoding" {
    var scratch_buf: [4096]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    // 4x2 RLE8 bottom-up:
    // bottom row (y=1): 3x idx 1, 1x idx 2, EOL
    // top row (y=0): absolute 3 bytes [2, 1, 0] + pad byte 0, 1x idx 1, EOB
    var rle8: [128]u8 = @splat(0);
    rle8[0] = 'B';
    rle8[1] = 'M';
    const px_off: usize = 54 + 3 * 4;
    writeU32LE(&rle8, 10, @intCast(px_off));
    writeU32LE(&rle8, 14, 40);
    writeI32LE(&rle8, 18, 4);
    writeI32LE(&rle8, 22, 2);
    writeU16LE(&rle8, 26, 1);
    writeU16LE(&rle8, 28, 8);
    writeU32LE(&rle8, 30, 1); // BI_RLE8
    writeU32LE(&rle8, 46, 3);
    // Palette: 0=black, 1=red (BGR 0,0,255), 2=green (BGR 0,255,0)
    rle8[54 + 4 + 2] = 255;
    rle8[54 + 8 + 1] = 255;
    const stream = [_]u8{
        3, 1, 1, 2, 0, 0, // row y=1: R, R, R, G
        0, 3, 2, 1, 0, 0, // abs 3: G, R, K (+pad)
        1, 1, 0, 1, // R + EOB
    };
    @memcpy(rle8[px_off .. px_off + stream.len], &stream);
    writeU32LE(&rle8, 2, @intCast(px_off + stream.len));

    var dst: [24]u8 = undefined;
    _ = try imgdec.decode(rle8[0 .. px_off + stream.len], &scratch, &dst, .{ .pixel_format = .rgb888 });
    // Top row y=0: G, R, K, R
    try std.testing.expectEqualSlices(u8, &.{ 0, 255, 0, 255, 0, 0, 0, 0, 0, 255, 0, 0 }, dst[0..12]);
    // Bottom row y=1: R, R, R, G
    try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 255, 0, 0, 255, 0, 0, 0, 255, 0 }, dst[12..24]);

    // 4x1 RLE4 bottom-up: run of 4 alternating 1,2 -> [1, 2, 1, 2], EOB
    var rle4: [128]u8 = @splat(0);
    rle4[0] = 'B';
    rle4[1] = 'M';
    writeU32LE(&rle4, 10, @intCast(px_off));
    writeU32LE(&rle4, 14, 40);
    writeI32LE(&rle4, 18, 4);
    writeI32LE(&rle4, 22, 1);
    writeU16LE(&rle4, 26, 1);
    writeU16LE(&rle4, 28, 4);
    writeU32LE(&rle4, 30, 2); // BI_RLE4
    writeU32LE(&rle4, 46, 3);
    rle4[54 + 4 + 2] = 255;
    rle4[54 + 8 + 1] = 255;
    const s4 = [_]u8{ 4, 0x12, 0, 1 };
    @memcpy(rle4[px_off .. px_off + s4.len], &s4);
    var dst4: [12]u8 = undefined;
    _ = try imgdec.decode(rle4[0 .. px_off + s4.len], &scratch, &dst4, .{ .pixel_format = .rgb888 });
    try std.testing.expectEqualSlices(u8, &.{ 255, 0, 0, 0, 255, 0, 255, 0, 0, 0, 255, 0 }, &dst4);
}

test "BMP corruption and negative cases" {
    var scratch_buf: [4096]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);
    var dst: [64]u8 = undefined;

    // MIN_INT32 height must not panic
    var bad: [64]u8 = @splat(0);
    bad[0] = 'B';
    bad[1] = 'M';
    writeU32LE(&bad, 10, 54);
    writeU32LE(&bad, 14, 40);
    writeI32LE(&bad, 18, 2);
    writeI32LE(&bad, 22, std.math.minInt(i32));
    writeU16LE(&bad, 26, 1);
    writeU16LE(&bad, 28, 24);
    try std.testing.expectError(error.InvalidDimensions, imgdec.decode(&bad, &scratch, &dst, .{}));

    // Destination too small
    const rgb = [_]u8{ 1, 2, 3, 4, 5, 6 };
    var valid: [128]u8 = undefined;
    const vlen = makeBmp24(2, 1, true, &rgb, &valid);
    var tiny_dst: [2]u8 = undefined;
    try std.testing.expectError(error.DestinationTooSmall, imgdec.decode(valid[0..vlen], &scratch, &tiny_dst, .{ .pixel_format = .rgb888 }));

    // Truncated pixel data
    try std.testing.expectError(error.TruncatedData, imgdec.decode(valid[0 .. vlen - 2], &scratch, &dst, .{ .pixel_format = .rgb888 }));
}

// ---- Inlined from tests/codec/png.zig ----

fn writeU32BE(buf: []u8, off: usize, v: u32) void {
    buf[off] = @truncate(v >> 24);
    buf[off + 1] = @truncate(v >> 16);
    buf[off + 2] = @truncate(v >> 8);
    buf[off + 3] = @truncate(v);
}

fn png_adler32(bytes: []const u8) u32 {
    var s1: u32 = 1;
    var s2: u32 = 0;
    for (bytes) |b| {
        s1 = (s1 + b) % 65521;
        s2 = (s2 + s1) % 65521;
    }
    return (s2 << 16) | s1;
}

fn appendChunk(out: []u8, pos: *usize, tag: *const [4]u8, payload: []const u8) void {
    writeU32BE(out, pos.*, @intCast(payload.len));
    @memcpy(out[pos.* + 4 .. pos.* + 8], tag);
    if (payload.len > 0) {
        @memcpy(out[pos.* + 8 .. pos.* + 8 + payload.len], payload);
    }
    const crc = png.crc32(out[pos.* + 4 .. pos.* + 8 + payload.len]);
    writeU32BE(out, pos.* + 8 + payload.len, crc);
    pos.* += 12 + payload.len;
}

fn zlibWrapStored(raw: []const u8, out: []u8) usize {
    var p: usize = 0;
    out[p] = 0x78;
    out[p + 1] = 0x01;
    p += 2;
    var off: usize = 0;
    while (true) {
        const rem = raw.len - off;
        const blk_len: usize = @min(rem, 65535);
        const is_final = (off + blk_len >= raw.len);
        out[p] = if (is_final) 0x01 else 0x00;
        p += 1;
        const l16: u16 = @intCast(blk_len);
        const nl16: u16 = ~l16;
        out[p] = @truncate(l16);
        out[p + 1] = @truncate(l16 >> 8);
        out[p + 2] = @truncate(nl16);
        out[p + 3] = @truncate(nl16 >> 8);
        p += 4;
        @memcpy(out[p .. p + blk_len], raw[off .. off + blk_len]);
        p += blk_len;
        off += blk_len;
        if (is_final) break;
    }
    const chk = png_adler32(raw);
    writeU32BE(out, p, chk);
    return p + 4;
}

fn paeth(a: u8, b: u8, c: u8) u8 {
    const p: i32 = @as(i32, a) + @as(i32, b) - @as(i32, c);
    const pa: u32 = @abs(p - @as(i32, a));
    const pb: u32 = @abs(p - @as(i32, b));
    const pc: u32 = @abs(p - @as(i32, c));
    if (pa <= pb and pa <= pc) return a;
    if (pb <= pc) return b;
    return c;
}

fn filterScanline(filter: u8, cur: []const u8, prev: []const u8, bpp: usize, out: []u8) void {
    out[0] = filter;
    for (0..cur.len) |i| {
        const a: u8 = if (i >= bpp) cur[i - bpp] else 0;
        const b: u8 = prev[i];
        const c: u8 = if (i >= bpp) prev[i - bpp] else 0;
        out[1 + i] = switch (filter) {
            0 => cur[i],
            1 => cur[i] -% a,
            2 => cur[i] -% b,
            3 => cur[i] -% @as(u8, @truncate((@as(u16, a) + @as(u16, b)) >> 1)),
            4 => cur[i] -% paeth(a, b, c),
            else => unreachable,
        };
    }
}

fn buildPng(
    w: u32,
    h: u32,
    bit_depth: u8,
    color_type: u8,
    interlace: u8,
    plte: ?[]const u8,
    trns: ?[]const u8,
    filtered_raw: []const u8,
    idat_chunk_size: usize,
    out: []u8,
) usize {
    var pos: usize = 0;
    @memcpy(out[0..8], &png.signature);
    pos = 8;

    var ihdr: [13]u8 = undefined;
    writeU32BE(&ihdr, 0, w);
    writeU32BE(&ihdr, 4, h);
    ihdr[8] = bit_depth;
    ihdr[9] = color_type;
    ihdr[10] = 0;
    ihdr[11] = 0;
    ihdr[12] = interlace;
    appendChunk(out, &pos, "IHDR", &ihdr);

    if (plte) |p| appendChunk(out, &pos, "PLTE", p);
    if (trns) |t| appendChunk(out, &pos, "tRNS", t);

    var zbuf: [16384]u8 = undefined;
    const zlen = zlibWrapStored(filtered_raw, &zbuf);

    var zoff: usize = 0;
    while (zoff < zlen) {
        const n = @min(idat_chunk_size, zlen - zoff);
        appendChunk(out, &pos, "IDAT", zbuf[zoff .. zoff + n]);
        zoff += n;
    }
    appendChunk(out, &pos, "IEND", &.{});
    return pos;
}

test "PNG Pillow optimized RGBA and Palette+tRNS exact pixel parity" {
    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    // 1. RGBA 19x13
    const info = try imgdec.probe(&fixtures.png_pillow_rgba);
    try std.testing.expectEqual(imgdec.Format.png, info.format);
    try std.testing.expectEqual(@as(u32, 19), info.width);
    try std.testing.expectEqual(@as(u32, 13), info.height);
    try std.testing.expect(info.has_alpha);

    var dst_rgba: [19 * 13 * 4]u8 = undefined;
    const res = try imgdec.decode(&fixtures.png_pillow_rgba, &scratch, &dst_rgba, .{ .pixel_format = .rgba8888 });
    try std.testing.expect(res.had_alpha);
    try std.testing.expectEqualSlices(u8, &fixtures.png_pillow_rgba_ref, &dst_rgba);
    try std.testing.expectEqual(@as(usize, 0), scratch.offset);

    // 2. Palette + tRNS 17x11
    var dst_pal: [17 * 11 * 4]u8 = undefined;
    const res_p = try imgdec.decode(&fixtures.png_pillow_pal, &scratch, &dst_pal, .{ .pixel_format = .rgba8888 });
    try std.testing.expect(res_p.had_alpha);
    try std.testing.expectEqualSlices(u8, &fixtures.png_pillow_pal_ref, &dst_pal);
}

test "PNG all 5 filter types (None, Sub, Up, Average, Paeth) + multi-IDAT streaming" {
    const w: u32 = 11;
    const h: u32 = 10;
    var rgba: [w * h * 4]u8 = undefined;
    for (0..h) |y| {
        for (0..w) |x| {
            const i = (y * w + x) * 4;
            rgba[i + 0] = @intCast((x * 23 + y * 13) % 256);
            rgba[i + 1] = @intCast((x * 7 + y * 31) % 256);
            rgba[i + 2] = @intCast(((x ^ y) * 29) % 256);
            rgba[i + 3] = @intCast((x * 19 + y * 5 + 100) % 256);
        }
    }

    const row_len = w * 4;
    var filtered: [h * (1 + row_len)]u8 = undefined;
    var zero_row: [row_len]u8 = @splat(0);
    for (0..h) |y| {
        const cur = rgba[y * row_len .. (y + 1) * row_len];
        const prev = if (y == 0) zero_row[0..] else rgba[(y - 1) * row_len .. y * row_len];
        const filter_type: u8 = @intCast(y % 5); // Cycles 0, 1, 2, 3, 4!
        filterScanline(filter_type, cur, prev, 4, filtered[y * (1 + row_len) .. (y + 1) * (1 + row_len)]);
    }

    var png_buf: [8192]u8 = undefined;
    // Split IDAT into tiny 7-byte chunks to stress multi-IDAT streaming!
    const png_len = buildPng(w, h, 8, 6, 0, null, null, &filtered, 7, &png_buf);

    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);
    var dst: [w * h * 4]u8 = undefined;
    _ = try imgdec.decode(png_buf[0..png_len], &scratch, &dst, .{ .pixel_format = .rgba8888 });
    try std.testing.expectEqualSlices(u8, &rgba, &dst);

    // Also test Gray8 and RGB565 outputs
    var dst_565: [w * h * 2]u8 = undefined;
    _ = try imgdec.decode(png_buf[0..png_len], &scratch, &dst_565, .{ .pixel_format = .rgb565 });
    const p0 = @as(u16, dst_565[0]) | (@as(u16, dst_565[1]) << 8);
    try std.testing.expectEqual(imgdec.pixel.rgbToRgb565(rgba[0], rgba[1], rgba[2]), p0);
}

test "PNG Adam7 interlacing across edge dimensions (1x1, 2x3, 7x5, 13x11)" {
    const x0 = [7]u32{ 0, 4, 0, 2, 0, 1, 0 };
    const y0 = [7]u32{ 0, 0, 4, 0, 2, 0, 1 };
    const dx = [7]u32{ 8, 8, 4, 4, 2, 2, 1 };
    const dy = [7]u32{ 8, 8, 8, 4, 4, 2, 2 };

    const dims = [_][2]u32{ .{ 1, 1 }, .{ 2, 3 }, .{ 7, 5 }, .{ 13, 11 } };
    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    for (dims) |d| {
        const w = d[0];
        const h = d[1];
        var expected: [13 * 11 * 3]u8 = undefined;
        for (0..h) |y| {
            for (0..w) |x| {
                const i = (y * w + x) * 3;
                expected[i + 0] = @intCast((x * 19 + y * 11 + 5) % 256);
                expected[i + 1] = @intCast((x * 3 + y * 29 + 40) % 256);
                expected[i + 2] = @intCast(((x * 7) ^ (y * 13)) % 256);
            }
        }

        // Encode Adam7 passes using Paeth + Sub + Up + Average filters
        var raw_stream: [4096]u8 = undefined;
        var rpos: usize = 0;
        var prev_buf: [13 * 3]u8 = undefined;
        var cur_buf: [13 * 3]u8 = undefined;

        for (0..7) |pass| {
            if (w <= x0[pass] or h <= y0[pass]) continue;
            const pw = (w - 1 - x0[pass]) / dx[pass] + 1;
            const ph = (h - 1 - y0[pass]) / dy[pass] + 1;
            const pstride = pw * 3;
            @memset(prev_buf[0..pstride], 0);
            for (0..ph) |py| {
                const sy = y0[pass] + py * dy[pass];
                for (0..pw) |px| {
                    const sx = x0[pass] + px * dx[pass];
                    const si = (sy * w + sx) * 3;
                    cur_buf[px * 3 + 0] = expected[si + 0];
                    cur_buf[px * 3 + 1] = expected[si + 1];
                    cur_buf[px * 3 + 2] = expected[si + 2];
                }
                const ftype: u8 = @intCast((pass + py) % 5);
                filterScanline(ftype, cur_buf[0..pstride], prev_buf[0..pstride], 3, raw_stream[rpos .. rpos + 1 + pstride]);
                rpos += 1 + pstride;
                @memcpy(prev_buf[0..pstride], cur_buf[0..pstride]);
            }
        }

        var png_buf: [8192]u8 = undefined;
        const png_len = buildPng(w, h, 8, 2, 1, null, null, raw_stream[0..rpos], 64, &png_buf);

        const info = try imgdec.probe(png_buf[0..png_len]);
        try std.testing.expect(info.is_progressive_or_interlaced);

        var dst: [13 * 11 * 3]u8 = undefined;
        _ = try imgdec.decode(png_buf[0..png_len], &scratch, dst[0 .. w * h * 3], .{ .pixel_format = .rgb888 });
        try std.testing.expectEqualSlices(u8, expected[0 .. w * h * 3], dst[0 .. w * h * 3]);
    }
}

test "PNG sub-byte gray (1/2/4-bit) + tRNS and 16-bit RGB + tRNS" {
    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    // 4-bit grayscale 4x1 with samples [0, 5, 10, 15], tRNS=5 -> pixel 1 alpha=0
    const raw4 = [_]u8{ 0, 0x05, 0xAF };
    const trns_g = [_]u8{ 0x00, 0x05 };
    var pbuf: [512]u8 = undefined;
    const plen = buildPng(4, 1, 4, 0, 0, null, &trns_g, &raw4, 64, &pbuf);
    var dst: [16]u8 = undefined;
    const res = try imgdec.decode(pbuf[0..plen], &scratch, &dst, .{ .pixel_format = .rgba8888 });
    try std.testing.expect(res.had_alpha);
    try std.testing.expectEqualSlices(u8, &.{
        0,   0,   0,   255,
        85,  85,  85,  0,
        170, 170, 170, 255,
        255, 255, 255, 255,
    }, &dst);

    // 16-bit RGB 2x1 with tRNS matching exact 16-bit triplet on pixel 0
    const raw16 = [_]u8{
        0, // filter none
        0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC, // pixel 0 (matches tRNS)
        0x12, 0x35, 0x56, 0x78, 0x9A, 0xBC, // pixel 1 (low byte differs -> opaque)
    };
    const trns_rgb = [_]u8{ 0x12, 0x34, 0x56, 0x78, 0x9A, 0xBC };
    const plen16 = buildPng(2, 1, 16, 2, 0, null, &trns_rgb, &raw16, 64, &pbuf);
    var dst16: [8]u8 = undefined;
    _ = try imgdec.decode(pbuf[0..plen16], &scratch, &dst16, .{ .pixel_format = .rgba8888 });
    try std.testing.expectEqualSlices(u8, &.{ 0x12, 0x56, 0x9A, 0, 0x12, 0x56, 0x9A, 255 }, &dst16);
}

test "PNG corruption cases: bad CRC, invalid filter, missing PLTE, truncated, OOS" {
    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);
    var dst: [19 * 13 * 4]u8 = undefined;

    // Flip 1 bit in IHDR CRC (byte 29) -> CRC failure
    var mutated = fixtures.png_pillow_rgba;
    mutated[29] ^= 0x01;
    try std.testing.expectError(error.CorruptData, imgdec.decode(&mutated, &scratch, &dst, .{}));

    // Flip 1 bit in IDAT payload -> CRC failure
    var mutated_idat = fixtures.png_pillow_rgba;
    mutated_idat[mutated_idat.len - 20] ^= 0x01;
    try std.testing.expectError(error.CorruptData, imgdec.decode(&mutated_idat, &scratch, &dst, .{}));

    // Truncated PNG
    try std.testing.expectError(error.TruncatedData, imgdec.decode(fixtures.png_pillow_rgba[0..25], &scratch, &dst, .{}));

    // Invalid filter byte = 5
    const bad_raw = [_]u8{ 5, 0, 0, 0 };
    var pbuf: [512]u8 = undefined;
    const plen = buildPng(1, 1, 8, 2, 0, null, null, &bad_raw, 64, &pbuf);
    try std.testing.expectError(error.CorruptData, imgdec.decode(pbuf[0..plen], &scratch, dst[0..4], .{}));

    // Indexed PNG missing PLTE
    const idx_raw = [_]u8{ 0, 0 };
    const plen_no_plte = buildPng(1, 1, 8, 3, 0, null, null, &idx_raw, 64, &pbuf);
    try std.testing.expectError(error.CorruptData, imgdec.decode(pbuf[0..plen_no_plte], &scratch, dst[0..4], .{}));

    // Tiny scratch arena fails cleanly with OutOfScratch
    var tiny_buf: [256]u8 = undefined;
    var tiny = ScratchArena.init(&tiny_buf);
    try std.testing.expectError(error.OutOfScratch, imgdec.decode(&fixtures.png_pillow_rgba, &tiny, &dst, .{}));
}

// ---- Inlined from tests/codec/jpeg.zig ----

fn expectClosePixels(expected: []const u8, actual: []const u8, max_tol: u8, avg_tol_x100: u64) !void {
    try std.testing.expectEqual(expected.len, actual.len);
    var sum_diff: u64 = 0;
    var max_diff: u8 = 0;
    for (expected, actual) |e, a| {
        const d: u8 = if (e >= a) e - a else a - e;
        if (d > max_diff) max_diff = d;
        sum_diff += d;
    }
    if (max_diff > max_tol or sum_diff * 100 > avg_tol_x100 * expected.len) {
        std.debug.print("expectClosePixels FAIL: max_diff={} (tol={}), avg_x100={} (tol={})\n", .{
            max_diff, max_tol, (sum_diff * 100) / expected.len, avg_tol_x100,
        });
    }
    try std.testing.expect(max_diff <= max_tol);
    try std.testing.expect(sum_diff * 100 <= avg_tol_x100 * expected.len);
}

test "JPEG Baseline 4:4:4, 4:2:2, 4:2:0, Grayscale, and DRI restart markers vs Pillow/libjpeg" {
    var scratch_buf: [128 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    // 1. Baseline 4:4:4 (19x13) - no chroma subsampling: exact integer IDCT matches within <= 2 LSB!
    {
        const info = try imgdec.probe(&fixtures.jpg_base_444);
        try std.testing.expectEqual(imgdec.Format.jpeg, info.format);
        try std.testing.expectEqual(@as(u32, 19), info.width);
        try std.testing.expectEqual(@as(u32, 13), info.height);
        try std.testing.expect(!info.is_progressive_or_interlaced);

        var dst: [19 * 13 * 3]u8 = undefined;
        const res = try imgdec.decode(&fixtures.jpg_base_444, &scratch, &dst, .{ .pixel_format = .rgb888 });
        try std.testing.expectEqual(@as(u32, 19 * 3), res.stride);
        try expectClosePixels(&fixtures.jpg_base_444_ref, &dst, 3, 100);
        try std.testing.expectEqual(@as(usize, 0), scratch.offset);
    }

    // 2. Baseline 4:2:2 (19x13) - triangle chroma upsampling matches libjpeg closely
    {
        var dst: [19 * 13 * 3]u8 = undefined;
        _ = try imgdec.decode(&fixtures.jpg_base_422, &scratch, &dst, .{ .pixel_format = .rgb888 });
        try expectClosePixels(&fixtures.jpg_base_422_ref, &dst, 4, 150);
    }

    // 3. Baseline 4:2:0 (19x13)
    {
        var dst: [19 * 13 * 3]u8 = undefined;
        _ = try imgdec.decode(&fixtures.jpg_base_420, &scratch, &dst, .{ .pixel_format = .rgb888 });
        try expectClosePixels(&fixtures.jpg_base_420_ref, &dst, 4, 150);
    }

    // 4. Baseline Grayscale (19x13)
    {
        var dst: [19 * 13]u8 = undefined;
        _ = try imgdec.decode(&fixtures.jpg_base_gray, &scratch, &dst, .{ .pixel_format = .gray8 });
        try expectClosePixels(&fixtures.jpg_base_gray_ref, &dst, 2, 50);
    }

    // 5. Baseline with DRI restart markers (17x15, restart_interval=1)
    {
        var dst: [17 * 15 * 3]u8 = undefined;
        _ = try imgdec.decode(&fixtures.jpg_base_dri, &scratch, &dst, .{ .pixel_format = .rgb888 });
        try expectClosePixels(&fixtures.jpg_base_dri_ref, &dst, 4, 150);
    }
}

test "JPEG Progressive SOF2 (4:2:0, 4:4:4, Grayscale) vs Pillow/libjpeg" {
    var scratch_buf: [128 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    // 1. Progressive Grayscale (19x13) - tests DC first/refine + AC first/refine + EOBRUN
    {
        const info = try imgdec.probe(&fixtures.jpg_prog_gray);
        try std.testing.expect(info.is_progressive_or_interlaced);
        try std.testing.expectEqual(@as(u32, 19), info.width);
        try std.testing.expectEqual(@as(u32, 13), info.height);

        var dst: [19 * 13]u8 = undefined;
        _ = try imgdec.decode(&fixtures.jpg_prog_gray, &scratch, &dst, .{ .pixel_format = .gray8 });
        try expectClosePixels(&fixtures.jpg_prog_gray_ref, &dst, 2, 50);
    }

    // 2. Progressive 4:4:4 (17x15)
    {
        var dst: [17 * 15 * 3]u8 = undefined;
        _ = try imgdec.decode(&fixtures.jpg_prog_444, &scratch, &dst, .{ .pixel_format = .rgb888 });
        try expectClosePixels(&fixtures.jpg_prog_444_ref, &dst, 3, 100);
    }

    // 3. Progressive 4:2:0 (19x13) - tests interleaved DC scans + non-interleaved AC scans with odd dimensions!
    {
        var dst: [19 * 13 * 3]u8 = undefined;
        _ = try imgdec.decode(&fixtures.jpg_prog_420, &scratch, &dst, .{ .pixel_format = .rgb888 });
        try expectClosePixels(&fixtures.jpg_prog_420_ref, &dst, 4, 150);
    }
}

test "JPEG CMYK/YCCK, all 4 pixel formats, padded stride, and row-streaming equivalence" {
    var scratch_buf: [128 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    // CMYK/YCCK 16x12
    var cmyk_dst: [16 * 12 * 3]u8 = undefined;
    _ = try imgdec.decode(&fixtures.jpg_cmyk, &scratch, &cmyk_dst, .{ .pixel_format = .rgb888 });
    try expectClosePixels(&fixtures.jpg_cmyk_ref, &cmyk_dst, 20, 400);

    // Verify row-streaming produces identical output to whole-surface decode for RGB565 & RGBA8888
    var whole_565: [19 * 13 * 2]u8 = undefined;
    _ = try imgdec.decode(&fixtures.jpg_base_444, &scratch, &whole_565, .{ .pixel_format = .rgb565 });

    const CollectCtx = struct {
        buf: [19 * 13 * 2]u8 = undefined,
        rows_seen: u32 = 0,
        fn onRow(ctx_raw: ?*anyopaque, y: u32, row: []const u8) imgdec.DecodeError!void {
            const self: *@This() = @ptrCast(@alignCast(ctx_raw.?));
            @memcpy(self.buf[y * 38 .. (y + 1) * 38], row);
            self.rows_seen += 1;
        }
    };
    var col = CollectCtx{};
    _ = try imgdec.decodeRows(
        &fixtures.jpg_base_444,
        &scratch,
        .{ .pixel_format = .rgb565 },
        .{ .ctx = &col, .on_row = CollectCtx.onRow },
    );
    try std.testing.expectEqual(@as(u32, 13), col.rows_seen);
    try std.testing.expectEqualSlices(u8, &whole_565, &col.buf);
}

test "JPEG corruption, unsupported SOF, truncation, and OutOfScratch" {
    var scratch_buf: [128 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);
    var dst: [19 * 13 * 4]u8 = undefined;

    // Unsupported SOF3 (lossless)
    const sof3 = [_]u8{ 0xFF, 0xD8, 0xFF, 0xC3, 0x00, 0x0B, 0x08, 0x00, 0x08, 0x00, 0x08, 0x01, 0x01, 0x11, 0x00, 0xFF, 0xD9 };
    try std.testing.expectError(error.UnsupportedFormat, imgdec.probe(&sof3));
    try std.testing.expectError(error.UnsupportedFormat, imgdec.decode(&sof3, &scratch, &dst, .{}));

    // Truncated header
    try std.testing.expectError(error.TruncatedData, imgdec.decode(fixtures.jpg_base_444[0..12], &scratch, &dst, .{}));

    // Zero quantization entry in DQT
    var bad_dqt: [7 + 64 + 2]u8 = @splat(0);
    @memcpy(bad_dqt[0..7], &[_]u8{ 0xFF, 0xD8, 0xFF, 0xDB, 0x00, 0x43, 0x00 });
    bad_dqt[71] = 0xFF;
    bad_dqt[72] = 0xD9;
    try std.testing.expectError(error.CorruptData, imgdec.decode(&bad_dqt, &scratch, &dst, .{}));

    // Tiny scratch fails cleanly on progressive coefficient allocation
    var tiny_buf: [1024]u8 = undefined;
    var tiny = ScratchArena.init(&tiny_buf);
    try std.testing.expectError(error.OutOfScratch, imgdec.decode(&fixtures.jpg_prog_420, &tiny, &dst, .{}));
}

test "HuffTable.build clears valid flag on rebuild failure and BitReader clamps start_pos" {
    var tbl = imgdec.jpeg_huff.HuffTable{};
    const good_counts: [16]u8 = .{ 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 };
    try tbl.build(&good_counts, &.{0x00});
    try std.testing.expect(tbl.valid);

    const over_counts: [16]u8 = .{ 3, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 };
    try std.testing.expectError(error.CorruptData, tbl.build(&over_counts, &.{ 0, 1, 2 }));
    try std.testing.expect(!tbl.valid);

    const data = [_]u8{ 0x11, 0x22 };
    var br = imgdec.jpeg_huff.BitReader.init(&data, 999);
    try std.testing.expectEqual(data.len, br.pos);
    try std.testing.expectError(error.CorruptData, br.decodeSymbol(&tbl));
}

// ---- Inlined from tests/codec/gif.zig ----

test "gif: decode 2x2 palette GIF89a into RGBA and Gray8" {
    const gif_bytes = [_]u8{
        0x47, 0x49, 0x46, 0x38, 0x39, 0x61, 0x02, 0x00, 0x02, 0x00, 0x81,
        0x00, 0x00, 0xFF, 0x00, 0x00, 0x00, 0xFF, 0x00, 0x00, 0x00, 0xFF,
        0xFF, 0xFF, 0xFF, 0x2C, 0x00, 0x00, 0x00, 0x00, 0x02, 0x00, 0x02,
        0x00, 0x00, 0x02, 0x03, 0x44, 0x34, 0x05, 0x00,
    };
    try std.testing.expectEqual(@as(?imgdec.Format, .gif), imgdec.sniff(&gif_bytes));
    const info = try imgdec.probe(&gif_bytes);
    try std.testing.expectEqual(@as(u32, 2), info.width);
    try std.testing.expectEqual(@as(u32, 2), info.height);
    try std.testing.expectEqual(imgdec.Format.gif, info.format);

    var backing: [32 * 1024]u8 align(16) = undefined;
    var scratch = imgdec.ScratchArena.init(&backing);
    var rgba: [16]u8 = undefined;
    const dec = try imgdec.decode(&gif_bytes, &scratch, &rgba, .{ .pixel_format = .rgba8888 });
    try std.testing.expectEqual(@as(u32, 16), dec.used_bytes);
    // Pixel (0,0)=red, (1,0)=green, (0,1)=blue, (1,1)=white
    try std.testing.expectEqualSlices(u8, &.{
        0xFF, 0x00, 0x00, 0xFF,
        0x00, 0xFF, 0x00, 0xFF,
        0x00, 0x00, 0xFF, 0xFF,
        0xFF, 0xFF, 0xFF, 0xFF,
    }, &rgba);
}

// ---- Inlined from tests/codec/adversarial_oom.zig ----

/// Build a valid RFC 1950/1951 fixed-Huffman zlib stream that expands 1 literal
/// byte (`0x00`) followed by `repeat_258_count` maximal 258-byte back-references
/// (distance 1), achieving >100:1 decompression expansion in tiny input size.
fn buildDeflateZipBomb(out: []u8, repeat_258_count: usize) usize {
    var bw: struct {
        buf: []u8,
        pos: usize = 0,
        acc: u32 = 0,
        bits: u5 = 0,

        fn putBits(self: *@This(), val: u32, count: u5) void {
            self.acc |= (val << self.bits);
            self.bits += count;
            while (self.bits >= 8) {
                self.buf[self.pos] = @truncate(self.acc);
                self.pos += 1;
                self.acc >>= 8;
                self.bits -= 8;
            }
        }

        fn putRevCode(self: *@This(), code: u16, len: u5) void {
            var rev: u32 = 0;
            var i: u5 = 0;
            while (i < len) : (i += 1) {
                rev = (rev << 1) | ((@as(u32, code) >> @intCast(i)) & 1);
            }
            self.putBits(rev, len);
        }

        fn flush(self: *@This()) void {
            if (self.bits > 0) {
                self.buf[self.pos] = @truncate(self.acc);
                self.pos += 1;
                self.acc = 0;
                self.bits = 0;
            }
        }
    } = .{ .buf = out };

    // Zlib header: CMF=0x78 (DEFLATE 32K), FLG=0x01 (check bits valid).
    out[0] = 0x78;
    out[1] = 0x01;
    bw.pos = 2;

    // BFINAL=1, BTYPE=01 (fixed Huffman).
    bw.putBits(1, 1);
    bw.putBits(1, 2);

    // Literal 0x00: fixed Huffman code 0b00110000 (8 bits).
    bw.putRevCode(0x30, 8);

    // Length 258 = symbol 285 -> fixed code 0b11000101 (8 bits, 0 extra bits).
    // Distance 1 = dist code 0 -> 5-bit 00000 (0 extra bits).
    for (0..repeat_258_count) |_| {
        bw.putRevCode(0b11000101, 8);
        bw.putBits(0, 5);
    }

    // End-of-block symbol 256 -> 7-bit 0000000.
    bw.putBits(0, 7);
    bw.flush();

    // Adler-32 of N zero bytes: s1 = 1, s2 = (1 + N) mod 65521? Actually each 0 byte adds s1=1 to s2!
    const total_zeros: u64 = 1 + @as(u64, repeat_258_count) * 258;
    const s1: u32 = 1;
    const s2: u32 = @intCast(total_zeros % 65521);
    const adler: u32 = (s2 << 16) | s1;
    std.mem.writeInt(u32, out[bw.pos..][0..4], adler, .big);
    bw.pos += 4;
    return bw.pos;
}

fn writePngChunk(out: []u8, pos: *usize, chunk_type: *const [4]u8, payload: []const u8) void {
    std.mem.writeInt(u32, out[pos.*..][0..4], @intCast(payload.len), .big);
    pos.* += 4;
    const crc_start = pos.*;
    @memcpy(out[pos.*..][0..4], chunk_type);
    pos.* += 4;
    if (payload.len > 0) {
        @memcpy(out[pos.*..][0..payload.len], payload);
        pos.* += payload.len;
    }
    const crc = std.hash.Crc32.hash(out[crc_start..pos.*]);
    std.mem.writeInt(u32, out[pos.*..][0..4], crc, .big);
    pos.* += 4;
}

test "adversarial: RFC 1951 DEFLATE zip bomb bounded without OOM or overflow" {
    var bomb_buf: [2048]u8 = undefined;
    // 500 * 258 = 129,001 expanded bytes from ~820 compressed bytes (>150x expansion).
    const bomb_len = buildDeflateZipBomb(&bomb_buf, 500);
    try std.testing.expect(bomb_len < 1024);

    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);

    // Direct decompress into tiny 512-byte output MUST reject with DestinationTooSmall and rewind.
    var tiny_out: [512]u8 = undefined;
    try std.testing.expectError(
        error.DestinationTooSmall,
        inflate.decompressZlib(bomb_buf[0..bomb_len], &scratch, &tiny_out, true),
    );
    try std.testing.expectEqual(@as(usize, 0), scratch.offset);

    // Embed the zip bomb inside a valid 16x16 RGBA PNG (only expects 16*(1+64)=1040 bytes).
    var png_buf: [4096]u8 = undefined;
    var pos: usize = 0;
    @memcpy(png_buf[0..8], &imgdec.png.signature);
    pos = 8;
    var ihdr: [13]u8 = undefined;
    std.mem.writeInt(u32, ihdr[0..4], 16, .big);
    std.mem.writeInt(u32, ihdr[4..8], 16, .big);
    ihdr[8] = 8; // bit depth
    ihdr[9] = 6; // RGBA
    ihdr[10] = 0;
    ihdr[11] = 0;
    ihdr[12] = 0;
    writePngChunk(&png_buf, &pos, "IHDR", &ihdr);
    writePngChunk(&png_buf, &pos, "IDAT", bomb_buf[0..bomb_len]);
    writePngChunk(&png_buf, &pos, "IEND", &.{});

    var dst: [16 * 16 * 4]u8 = undefined;
    const res = imgdec.decode(png_buf[0..pos], &scratch, &dst, .{
        .pixel_format = .rgba8888,
        .max_width = 64,
        .max_height = 64,
    });
    // Must either reject the trailing over-expansion or stop cleanly at 16x16 with zero scratch leak.
    if (res) |decoded| {
        try std.testing.expectEqual(@as(u32, 16), decoded.width);
        try std.testing.expectEqual(@as(u32, 16), decoded.height);
    } else |_| {}
    try std.testing.expectEqual(@as(usize, 0), scratch.offset);
}

test "adversarial: huge-header dimension bombs across PNG, JPEG, BMP, and GIF" {
    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var scratch = ScratchArena.init(&scratch_buf);
    var dst: [4096]u8 = undefined;

    // 1. PNG claiming 0x7FFF_FFFF x 0x7FFF_FFFF pixels.
    {
        var png_buf: [128]u8 = undefined;
        var pos: usize = 0;
        @memcpy(png_buf[0..8], &imgdec.png.signature);
        pos = 8;
        var ihdr: [13]u8 = undefined;
        std.mem.writeInt(u32, ihdr[0..4], 0x7FFF_FFFF, .big);
        std.mem.writeInt(u32, ihdr[4..8], 0x7FFF_FFFF, .big);
        ihdr[8] = 8;
        ihdr[9] = 6;
        ihdr[10] = 0;
        ihdr[11] = 0;
        ihdr[12] = 0;
        writePngChunk(&png_buf, &pos, "IHDR", &ihdr);
        writePngChunk(&png_buf, &pos, "IEND", &.{});
        try std.testing.expect(std.meta.isError(imgdec.decode(png_buf[0..pos], &scratch, &dst, .{
            .pixel_format = .rgba8888,
            .max_width = 1024,
            .max_height = 1024,
        })));
        try std.testing.expectEqual(@as(usize, 0), scratch.offset);
    }

    // 2. JPEG SOF0 claiming 65535 x 65535.
    {
        const jpeg_bomb = [_]u8{
            0xFF, 0xD8, // SOI
            0xFF, 0xC0, 0x00, 0x11, // SOF0, len 17
            0x08, // 8-bit precision
            0xFF, 0xFF, // height = 65535
            0xFF, 0xFF, // width = 65535
            0x03, // 3 components
            0x01,
            0x11,
            0x00,
            0x02,
            0x11,
            0x01,
            0x03,
            0x11,
            0x01,
            0xFF, 0xD9, // EOI
        };
        try std.testing.expect(std.meta.isError(imgdec.decode(&jpeg_bomb, &scratch, &dst, .{
            .pixel_format = .rgb888,
            .max_width = 1024,
            .max_height = 1024,
        })));
        try std.testing.expectEqual(@as(usize, 0), scratch.offset);
    }

    // 3. BMP claiming 0x7FFF_0000 x -0x7FFF_0000 (signed height overflow) and huge offset.
    {
        var bmp_bomb: [64]u8 = @splat(0);
        bmp_bomb[0] = 'B';
        bmp_bomb[1] = 'M';
        std.mem.writeInt(u32, bmp_bomb[2..6], 64, .little);
        std.mem.writeInt(u32, bmp_bomb[10..14], 0xFFFF_FFF0, .little);
        std.mem.writeInt(u32, bmp_bomb[14..18], 40, .little);
        std.mem.writeInt(i32, bmp_bomb[18..22], 0x7FFF_0000, .little);
        std.mem.writeInt(i32, bmp_bomb[22..26], -0x7FFF_0000, .little);
        std.mem.writeInt(u16, bmp_bomb[26..28], 1, .little);
        std.mem.writeInt(u16, bmp_bomb[28..30], 32, .little);
        try std.testing.expect(std.meta.isError(imgdec.decode(&bmp_bomb, &scratch, &dst, .{
            .pixel_format = .rgba8888,
            .max_width = 1024,
            .max_height = 1024,
        })));
        try std.testing.expectEqual(@as(usize, 0), scratch.offset);
    }

    // 4. GIF89a claiming 65535 x 65535 logical screen + malicious LZW min code size = 255.
    {
        const gif_bomb = [_]u8{
            'G', 'I', 'F', '8', '9', 'a',
            0xFF, 0xFF, 0xFF, 0xFF, // 65535 x 65535
            0x00, 0x00, 0x00, 0x2C,
            0x00, 0x00, 0x00, 0x00,
            0xFF, 0xFF, 0xFF, 0xFF,
            0x00,
            0xFF, // invalid LZW min code size
            0x00,
            0x3B,
        };
        try std.testing.expect(std.meta.isError(imgdec.decode(&gif_bomb, &scratch, &dst, .{
            .pixel_format = .rgba8888,
            .max_width = 1024,
            .max_height = 1024,
        })));
        try std.testing.expectEqual(@as(usize, 0), scratch.offset);
    }
}

test "OOM resilience: tight scratch-budget sweep recovers cleanly for subsequent decodes" {
    var full_scratch: [96 * 1024]u8 align(16) = undefined;
    var dst: [64 * 64 * 4]u8 = undefined;

    const tight_budgets = [_]usize{ 0, 1, 16, 64, 256, 1024, 4096, 16384, 32768 };
    const valid_streams = [_][]const u8{
        &fixtures.png_pillow_rgba,
        &fixtures.png_pillow_pal,
        &fixtures.jpg_base_420,
        &fixtures.jpg_prog_420,
    };

    for (valid_streams) |stream| {
        for (tight_budgets) |cap| {
            var scratch = ScratchArena.init(full_scratch[0..cap]);
            _ = imgdec.decode(stream, &scratch, &dst, .{
                .pixel_format = .rgba8888,
                .max_width = 64,
                .max_height = 64,
            }) catch |err| {
                // Only clean bounded resource/scratch errors expected under OOM.
                try std.testing.expect(
                    err == error.OutOfScratch or err == error.OutOfMemory,
                );
            };
            try std.testing.expectEqual(@as(usize, 0), scratch.offset);
        }

        // After repeated OOM failures, a full-budget decode MUST succeed cleanly!
        var ok_scratch = ScratchArena.init(&full_scratch);
        const decoded = try imgdec.decode(stream, &ok_scratch, &dst, .{
            .pixel_format = .rgba8888,
            .max_width = 64,
            .max_height = 64,
        });
        try std.testing.expect(decoded.width > 0 and decoded.height > 0);
        try std.testing.expectEqual(@as(usize, 0), ok_scratch.offset);
    }
}

// ---- Inlined from tests/codec/fuzz.zig ----

const bmp_seed = [_]u8{
    'B',  'M',  70,   0,    0, 0, 0,    0,    0,    0,    54,   0,    0,    0,
    40,   0,    0,    0,    2, 0, 0,    0,    2,    0,    0,    0,    1,    0,
    24,   0,    0,    0,    0, 0, 16,   0,    0,    0,    0,    0,    0,    0,
    0,    0,    0,    0,    0, 0, 0,    0,    0,    0,    0,    0,    0x10, 0x20,
    0x30, 0x40, 0x50, 0x60, 0, 0, 0x70, 0x80, 0x90, 0xA0, 0xB0, 0xC0, 0,    0,
};

fn fuzzOne(data: []const u8, scratch: *ScratchArena, dst: []u8, fmt_idx: usize) void {
    const px_formats = [_]imgdec.PixelFormat{ .gray8, .rgb565, .rgb888, .rgba8888 };
    const px = px_formats[fmt_idx % px_formats.len];

    _ = imgdec.sniff(data);
    _ = imgdec.probe(data) catch {};
    _ = imgdec.decode(data, scratch, dst, .{
        .pixel_format = px,
        .max_width = 64,
        .max_height = 64,
    }) catch {};

    // Invariant: scratch cursor MUST rewind to 0 after every decode attempt.
    std.debug.assert(scratch.offset == 0);
}

fn mutateCorpus(
    rng: std.Random,
    seed: []const u8,
    iterations: usize,
    scratch_buf: []u8,
    dst: []u8,
) void {
    var mut_buf: [2048]u8 = undefined;
    const base_len = @min(seed.len, mut_buf.len);
    const scratch_caps = [_]usize{ 0, 64, 1024, 16 * 1024, scratch_buf.len };

    for (0..iterations) |iter| {
        @memcpy(mut_buf[0..base_len], seed[0..base_len]);
        var len: usize = base_len;

        const op = rng.uintLessThan(u8, 5);
        switch (op) {
            0 => {
                // Bit flips (1..4 random bits)
                const flips = rng.intRangeAtMost(usize, 1, 4);
                for (0..flips) |_| {
                    const idx = rng.uintLessThan(usize, len);
                    const bit: u3 = rng.int(u3);
                    mut_buf[idx] ^= (@as(u8, 1) << bit);
                }
            },
            1 => {
                // Truncate at random point
                len = rng.uintLessThan(usize, len + 1);
            },
            2 => {
                // Overwrite 1..8 bytes with boundary values (0x00, 0xFF, 0x7F, 0x80)
                const count = rng.intRangeAtMost(usize, 1, @min(@as(usize, 8), len));
                const start = rng.uintLessThan(usize, len - count + 1);
                const vals = [_]u8{ 0x00, 0xFF, 0x7F, 0x80, 0x01, 0xFE };
                for (0..count) |k| {
                    mut_buf[start + k] = vals[rng.uintLessThan(usize, vals.len)];
                }
            },
            3 => {
                // Splice / swap random range
                if (len >= 4) {
                    const a = rng.uintLessThan(usize, len);
                    const b = rng.uintLessThan(usize, len);
                    const tmp = mut_buf[a];
                    mut_buf[a] = mut_buf[b];
                    mut_buf[b] = tmp;
                }
            },
            else => {
                // Append random trailing garbage
                const extra = rng.intRangeAtMost(usize, 1, @min(@as(usize, 32), mut_buf.len - len));
                rng.bytes(mut_buf[len .. len + extra]);
                len += extra;
            },
        }

        const cap = scratch_caps[iter % scratch_caps.len];
        var scratch = ScratchArena.init(scratch_buf[0..cap]);
        fuzzOne(mut_buf[0..len], &scratch, dst, iter);
    }
}

test "seeded fuzz: random bytes + mutated BMP, PNG, Baseline & Progressive JPEG" {
    var prng = std.Random.DefaultPrng.init(0x5241_3846_5731_3630);
    const rng = prng.random();

    var scratch_buf: [64 * 1024]u8 align(16) = undefined;
    var dst: [64 * 64 * 4]u8 = undefined;

    // 1. Pure random inputs (0..256 bytes)
    var rand_buf: [256]u8 = undefined;
    for (0..400) |i| {
        const len = rng.uintLessThan(usize, rand_buf.len + 1);
        rng.bytes(rand_buf[0..len]);
        var scratch = ScratchArena.init(&scratch_buf);
        fuzzOne(rand_buf[0..len], &scratch, &dst, i);
    }

    // 2. Mutated BMP corpus
    mutateCorpus(rng, &bmp_seed, 500, &scratch_buf, &dst);

    // 3. Mutated PNG corpora (RGBA + Palette)
    mutateCorpus(rng, &fixtures.png_pillow_rgba, 500, &scratch_buf, &dst);
    mutateCorpus(rng, &fixtures.png_pillow_pal, 300, &scratch_buf, &dst);

    // 4. Mutated JPEG corpora (Baseline 4:2:0, DRI, Progressive 4:2:0, CMYK)
    mutateCorpus(rng, &fixtures.jpg_base_420, 500, &scratch_buf, &dst);
    mutateCorpus(rng, &fixtures.jpg_base_dri, 300, &scratch_buf, &dst);
    mutateCorpus(rng, &fixtures.jpg_prog_420, 500, &scratch_buf, &dst);
    mutateCorpus(rng, &fixtures.jpg_cmyk, 250, &scratch_buf, &dst);
}
