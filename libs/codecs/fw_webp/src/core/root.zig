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

test {
    _ = arena;
    _ = container;
    _ = bit_reader;
    _ = vp8l_huffman;
    _ = vp8l_transforms;
    _ = vp8l;
    _ = alph;
    _ = vp8;
}

const testing = std.testing;
const webp = @This();
const fixtures = @import("golden_fixtures");
const Sha256 = std.crypto.hash.sha2.Sha256;

// ---- Inlined from tests/unit.zig ----

test "ScratchArena alignment, rewind, high_water, and exhaustion" {
    var backing: [128]u8 align(16) = undefined;
    var a = webp.ScratchArena.init(&backing);

    const b1 = try a.allocBytes(3, 1);
    try testing.expectEqual(@as(usize, 3), b1.len);

    const m = a.mark();
    const u32s = try a.allocZeroed(u32, 8);
    try testing.expect(@intFromPtr(u32s.ptr) % @alignOf(u32) == 0);
    for (u32s) |v| try testing.expectEqual(@as(u32, 0), v);

    try testing.expectError(error.ScratchExhausted, a.allocBytes(200, 1));
    const hw = a.high_water;
    try testing.expect(hw >= 36);

    a.rewind(m);
    try testing.expectEqual(@as(usize, 3), a.offset);
    try testing.expectEqual(hw, a.high_water);
}

test "container probe enforces dimension limits and rejects malformed headers" {
    try testing.expectError(error.EmptyInput, webp.probe(&.{}));
    try testing.expectError(error.Truncated, webp.probe("RIFF\x04\x00\x00\x00WEBP"));
    try testing.expectError(error.InvalidHeader, webp.probe("XXXX\x10\x00\x00\x00WEBPVP8L\x05\x00\x00\x00\x2f\x00\x00\x00\x00"));

    // Construct minimal oversized VP8L header: 8193 x 2
    var oversized: [25]u8 = undefined;
    @memcpy(oversized[0..4], "RIFF");
    std.mem.writeInt(u32, oversized[4..8], 17, .little);
    @memcpy(oversized[8..12], "WEBP");
    @memcpy(oversized[12..16], "VP8L");
    std.mem.writeInt(u32, oversized[16..20], 5, .little);
    oversized[20] = 0x2f;
    std.mem.writeInt(u32, oversized[21..25], (8193 - 1) | ((2 - 1) << 14), .little);

    const info = try webp.probe(&oversized);
    try testing.expectEqual(@as(u32, 8193), info.width);
    try testing.expectEqual(@as(u32, 2), info.height);
    try testing.expectError(error.DimensionTooLarge, webp.probeWithLimit(&oversized, 8192));

    // Reject non-zero VP8L version bits.
    var bad_ver = oversized;
    std.mem.writeInt(u32, bad_ver[21..25], (1 << 29), .little);
    try testing.expectError(error.UnsupportedVersion, webp.probe(&bad_ver));

    // Reject VP8X with reserved flags set.
    var bad_vp8x: [30]u8 = @splat(0);
    @memcpy(bad_vp8x[0..4], "RIFF");
    std.mem.writeInt(u32, bad_vp8x[4..8], 22, .little);
    @memcpy(bad_vp8x[8..12], "WEBP");
    @memcpy(bad_vp8x[12..16], "VP8X");
    std.mem.writeInt(u32, bad_vp8x[16..20], 10, .little);
    bad_vp8x[20] = 0x80; // reserved bit 7
    try testing.expectError(error.InvalidHeader, webp.probe(&bad_vp8x));
}

test "container probe detects VP8X animation and decode rejects animation cleanly" {
    var anim: [30]u8 = @splat(0);
    @memcpy(anim[0..4], "RIFF");
    std.mem.writeInt(u32, anim[4..8], 22, .little);
    @memcpy(anim[8..12], "WEBP");
    @memcpy(anim[12..16], "VP8X");
    std.mem.writeInt(u32, anim[16..20], 10, .little);
    anim[20] = 0x02; // animation flag
    anim[24] = 15; // width - 1 = 15 -> 16
    anim[27] = 7; // height - 1 = 7 -> 8

    const info = try webp.probe(&anim);
    try testing.expect(info.has_animation);
    try testing.expectEqual(@as(u32, 16), info.width);
    try testing.expectEqual(@as(u32, 8), info.height);

    var scratch_buf: [1024]u8 = undefined;
    var scratch = webp.ScratchArena.init(&scratch_buf);
    var out: [16 * 8 * 4]u8 = undefined;
    try testing.expectError(error.UnsupportedAnimation, webp.decodeRgba(&anim, &scratch, &out, 16 * 4, .{}));
}

test "LsbBitReader reads multi-width LSB fields and detects EOF on consume" {
    const bytes = [_]u8{ 0b10110100, 0b01101010 };
    var r = webp.bit_reader.LsbBitReader.init(&bytes);
    try testing.expectEqual(@as(u32, 0b100), try r.readBits(3));
    try testing.expectEqual(@as(u32, 0b10110), try r.readBits(5));
    try testing.expectEqual(@as(u32, 0b01101010), try r.readBits(8));
    // Peeking past EOF zero-pads safely, but consuming returns UnexpectedEof.
    try testing.expectEqual(@as(u32, 0), r.peekBits(8));
    try testing.expectError(error.UnexpectedEof, r.consumeBits(1));
}

test "VP8L Huffman table builds two-level (>8-bit) codes and rejects invalid Kraft sums" {
    var backing: [16 * 1024]u8 align(8) = undefined;
    var a = webp.ScratchArena.init(&backing);

    // 10-bit code lengths forming a complete binary tree (10 symbols: 1,2,3,4,5,6,7,8,9,9)
    // wait: 1/2+1/4+...+1/512 + 1/512 = 1 -> 10 symbols with lengths 1,2,3,4,5,6,7,8,9,9!
    const lens = [_]u8{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 9 };
    const tbl = try webp.vp8l_huffman.buildTable(&lens, &a);

    // Canonical code for symbol 8 (len 9) is 0b111111110 -> reversed LSB-first is 0b011111111.
    // Canonical code for symbol 9 (len 9) is 0b111111111 -> reversed LSB-first is 0b111111111.
    // Encode: sym0 (0, 1b), sym8 (0b011111111, 9b), sym9 (0b111111111, 9b) => 19 bits = 3 bytes
    // bits: 0 | 0 11111111 | 1 11111111
    // byte0 (bits 0..7): bit0=0, bits1..7=1 -> 0b11111110 = 0xFE (wait: sym8 rev is 0b011111111 => LSB=1..1, bit8=0!)
    // Let's construct with exact LSB bit packer:
    var packed_bits: u32 = 0;
    var bit_pos: u5 = 0;
    // sym0: code 0 (len 1) -> rev 0
    bit_pos += 1;
    // sym8: code 0x1FE (len 9) -> rev = 0x0FF (bits 0..7 = 1, bit 8 = 0)
    packed_bits |= (@as(u32, 0x0FF) << bit_pos);
    bit_pos += 9;
    // sym9: code 0x1FF (len 9) -> rev = 0x1FF
    packed_bits |= (@as(u32, 0x1FF) << bit_pos);

    const stream = [_]u8{
        @truncate(packed_bits),
        @truncate(packed_bits >> 8),
        @truncate(packed_bits >> 16),
    };
    var reader = webp.bit_reader.LsbBitReader.init(&stream);
    try testing.expectEqual(@as(u16, 0), try tbl.decode(&reader));
    try testing.expectEqual(@as(u16, 8), try tbl.decode(&reader));
    try testing.expectEqual(@as(u16, 9), try tbl.decode(&reader));

    // Over-subscribed tree must fail.
    const bad_over = [_]u8{ 1, 1, 1 };
    try testing.expectError(error.InvalidHuffmanTree, webp.vp8l_huffman.buildTable(&bad_over, &a));

    // Under-subscribed tree must fail.
    const bad_under = [_]u8{ 2, 2, 2 };
    try testing.expectError(error.InvalidHuffmanTree, webp.vp8l_huffman.buildTable(&bad_under, &a));
}

test "VP8L inverse transforms (subtract-green, color-indexing, predictor)" {
    // Subtract-green inverse adds green to R and B mod 256.
    var sg = [_]u32{0xff_10_20_f0};
    webp.vp8l_transforms.applySubtractGreenInverse(&sg);
    try testing.expectEqual(@as(u32, 0xff_30_20_10), sg[0]);

    // Color-indexing 2-bit packing (4 pixels per word, width = 5 -> packed_width = 2).
    const pal = [_]u32{ 0xff111111, 0xff222222, 0xff333333, 0xff444444 };
    var idx_px = [_]u32{
        // packed green byte: px0=0, px1=1, px2=2, px3=3 => 0b11_10_01_00 = 0xE4
        0x0000_E4_00,
        // packed green byte: px4=2 => 0x02
        0x0000_02_00,
        0,
        0,
        0,
    };
    const ci = webp.vp8l_transforms.Transform{
        .kind = .color_indexing,
        .bits = 2,
        .xsize = 5,
        .ysize = 1,
        .data = &pal,
        .color_table_size = 4,
    };
    webp.vp8l_transforms.applyColorIndexingInverse(&ci, &idx_px);
    try testing.expectEqualSlices(u32, &[_]u32{ pal[0], pal[1], pal[2], pal[3], pal[2] }, &idx_px);

    // Invalid predictor mode (>13) returns InvalidTransform.
    const bad_pred_data = [_]u32{0x0000_0e_00}; // mode 14 in green channel
    var ppx = [_]u32{ 0, 0, 0, 0 };
    const pt = webp.vp8l_transforms.Transform{
        .kind = .predictor,
        .bits = 2,
        .xsize = 2,
        .ysize = 2,
        .data = &bad_pred_data,
    };
    try testing.expectError(error.InvalidTransform, webp.vp8l_transforms.applyPredictorInverse(&pt, &ppx));
}

test "ALPH raw decoder supports all 4 filter modes (none, horizontal, vertical, gradient)" {
    const orig = [_]u8{
        10, 20, 35, 50,
        15, 30, 50, 75,
        25, 45, 70, 95,
    };
    var scratch_buf: [4096]u8 = undefined;
    var scratch = webp.ScratchArena.init(&scratch_buf);

    for (0..4) |f_idx| {
        const filter: webp.alph.FilterMethod = @fromBackingInt(@intCast(@as(u2, @intCast(f_idx))));
        var chunk: [1 + orig.len]u8 = undefined;
        chunk[0] = @as(u8, @intCast(f_idx)) << 2; // compression=0 (raw), filter=f_idx

        // Forward-filter `orig` into `chunk[1..]`.
        const w: usize = 4;
        const h: usize = 3;
        for (0..h) |y| {
            for (0..w) |x| {
                const cur = orig[y * w + x];
                const pred: u8 = switch (filter) {
                    .none => 0,
                    .horizontal => if (x > 0) orig[y * w + x - 1] else if (y > 0) orig[(y - 1) * w] else 0,
                    .vertical => if (y > 0) orig[(y - 1) * w + x] else if (x > 0) orig[x - 1] else 0,
                    .gradient => blk: {
                        if (x == 0 and y == 0) break :blk 0;
                        if (y == 0) break :blk orig[x - 1];
                        if (x == 0) break :blk orig[(y - 1) * w];
                        const p = @as(i32, orig[y * w + x - 1]) +
                            @as(i32, orig[(y - 1) * w + x]) -
                            @as(i32, orig[(y - 1) * w + x - 1]);
                        break :blk @intCast(std.math.clamp(p, 0, 255));
                    },
                };
                chunk[1 + y * w + x] = cur -% pred;
            }
        }

        const decoded = try webp.alph.decodeAlphaPlane(&chunk, 4, 3, &scratch);
        try testing.expectEqualSlices(u8, &orig, decoded);
        scratch.reset();
    }

    // Reserved header bits and compression methods must be rejected.
    try testing.expectError(error.InvalidAlphaChunk, webp.alph.decodeAlphaPlane(&.{0x40}, 1, 1, &scratch));
    try testing.expectError(error.InvalidAlphaChunk, webp.alph.decodeAlphaPlane(&.{0x02}, 1, 1, &scratch));
}

test "VP8 IDCT DC-only equivalence, WHT, and BT.601 YUV->RGB" {
    // Full IDCT with only DC coeff must match transformDcAdd exactly.
    var coeffs: [16]i16 = @splat(0);
    coeffs[0] = 123;
    var blk_full: [16]u8 = @splat(100);
    var blk_dc: [16]u8 = @splat(100);
    webp.vp8_predict.transformIdctAdd(&coeffs, &blk_full, 4);
    webp.vp8_predict.transformDcAdd(123, &blk_dc, 4);
    try testing.expectEqualSlices(u8, &blk_full, &blk_dc);

    // WHT with constant DC=16 -> all 16 subblocks receive (16 + 3) >> 3 = 2.
    var wht_in: [16]i16 = @splat(0);
    wht_in[0] = 16;
    var wht_out: [16]i16 = undefined;
    webp.vp8_predict.transformWht(&wht_in, &wht_out);
    for (wht_out) |v| try testing.expectEqual(@as(i16, 2), v);

    // BT.601 neutral black (16, 128, 128) -> (0, 0, 0) and white (235, 128, 128) -> (255, 255, 255).
    try testing.expectEqual(@as(u8, 0), webp.vp8_yuv.yuvToR(16, 128));
    try testing.expectEqual(@as(u8, 0), webp.vp8_yuv.yuvToG(16, 128, 128));
    try testing.expectEqual(@as(u8, 0), webp.vp8_yuv.yuvToB(16, 128));
    try testing.expectEqual(@as(u8, 255), webp.vp8_yuv.yuvToR(235, 128));
    try testing.expectEqual(@as(u8, 255), webp.vp8_yuv.yuvToG(235, 128, 128));
    try testing.expectEqual(@as(u8, 255), webp.vp8_yuv.yuvToB(235, 128));
}

// ---- Inlined from tests/golden.zig ----

var g_scratch: [512 * 1024]u8 align(16) = undefined;
var g_out: [128 * 128 * 4]u8 = undefined;
var g_out2: [128 * 128 * 4]u8 = undefined;

test "all golden fixtures match libwebp RGBA SHA-256 bit-for-bit" {
    for (fixtures.cases) |tc| {
        const info = try webp.probe(tc.data);
        try testing.expectEqual(tc.width, info.width);
        try testing.expectEqual(tc.height, info.height);
        try testing.expectEqualStrings(@tagName(tc.format), @tagName(info.format));
        try testing.expectEqual(tc.has_alpha, info.has_alpha);

        const rec = webp.recommendedScratchBytes(info);
        try testing.expect(rec <= g_scratch.len);

        var scratch = webp.ScratchArena.init(g_scratch[0..rec]);
        const stride: usize = tc.width * 4;
        const needed: usize = tc.height * stride;
        const dst = g_out[0..needed];
        @memset(dst, 0xCC);

        const dec_info = try webp.decodeRgba(tc.data, &scratch, dst, stride, .{});
        try testing.expectEqual(tc.width, dec_info.width);
        try testing.expectEqual(tc.height, dec_info.height);
        try testing.expectEqual(@as(usize, 0), scratch.offset);
        try testing.expect(scratch.high_water <= rec);

        var digest: [32]u8 = undefined;
        Sha256.hash(dst, &digest, .{});
        if (!std.mem.eql(u8, &tc.rgba_sha256, &digest)) {
            std.debug.print("MISMATCH on golden case '{s}' ({d}x{d}, {s})\n", .{
                tc.name, tc.width, tc.height, @tagName(tc.format),
            });
            return error.TestExpectedEqual;
        }
    }
}

test "RGB888 decode matches RGBA8888 RGB channels on all golden fixtures" {
    for (fixtures.cases) |tc| {
        var scratch = webp.ScratchArena.init(&g_scratch);
        const rgba_stride: usize = tc.width * 4;
        const rgba_len: usize = tc.height * rgba_stride;
        _ = try webp.decodeRgba(tc.data, &scratch, g_out[0..rgba_len], rgba_stride, .{});

        const rgb_stride: usize = tc.width * 3;
        const rgb_len: usize = tc.height * rgb_stride;
        _ = try webp.decodeRgb(tc.data, &scratch, g_out2[0..rgb_len], rgb_stride, .{});

        const total_px: usize = @as(usize, tc.width) * @as(usize, tc.height);
        for (0..total_px) |i| {
            try testing.expectEqual(g_out[i * 4 + 0], g_out2[i * 3 + 0]);
            try testing.expectEqual(g_out[i * 4 + 1], g_out2[i * 3 + 1]);
            try testing.expectEqual(g_out[i * 4 + 2], g_out2[i * 3 + 2]);
        }
    }
}

test "region and scanline crop decode matches full frame across VP8L, VP8, and VP8X+ALPH" {
    const region_cases = [_]struct {
        data: []const u8,
        reg: webp.Region,
    }{
        // Odd sub-region inside VP8L with transforms/alpha
        .{ .data = &fixtures.lossless_rich_48x36_data, .reg = .{ .x = 7, .y = 5, .width = 19, .height = 13 } },
        // Single scanline strip inside VP8L palette image
        .{ .data = &fixtures.lossless_pal_4bit_data, .reg = .{ .x = 0, .y = 9, .width = 27, .height = 1 } },
        // Odd sub-region inside VP8 lossy image
        .{ .data = &fixtures.lossy_complex_48x36_data, .reg = .{ .x = 5, .y = 7, .width = 23, .height = 17 } },
        // Single scanline strip inside odd-dimension VP8 lossy image
        .{ .data = &fixtures.lossy_odd_17x13_data, .reg = .{ .x = 3, .y = 6, .width = 11, .height = 1 } },
        // Sub-region inside VP8X + ALPH + VP8 image
        .{ .data = &fixtures.lossy_vp8x_alph_32x24_data, .reg = .{ .x = 9, .y = 4, .width = 15, .height = 11 } },
    };

    for (region_cases) |rc| {
        var scratch = webp.ScratchArena.init(&g_scratch);
        const info = try webp.probe(rc.data);
        const full_stride: usize = info.width * 4;
        const full_len: usize = info.height * full_stride;
        _ = try webp.decodeRgba(rc.data, &scratch, g_out[0..full_len], full_stride, .{});

        // Use a padded stride (+7 bytes) to verify padding bytes are preserved.
        const reg_stride: usize = rc.reg.width * 4 + 7;
        const reg_len: usize = rc.reg.height * reg_stride;
        @memset(g_out2[0..reg_len], 0x5A);
        _ = try webp.decodeRgba(rc.data, &scratch, g_out2[0..reg_len], reg_stride, .{
            .region = rc.reg,
        });

        for (0..rc.reg.height) |dy| {
            const full_row_off = (@as(usize, rc.reg.y) + dy) * full_stride + @as(usize, rc.reg.x) * 4;
            const reg_row_off = dy * reg_stride;
            try testing.expectEqualSlices(
                u8,
                g_out[full_row_off .. full_row_off + rc.reg.width * 4],
                g_out2[reg_row_off .. reg_row_off + rc.reg.width * 4],
            );
            for (0..7) |pad_i| {
                try testing.expectEqual(@as(u8, 0x5A), g_out2[reg_row_off + rc.reg.width * 4 + pad_i]);
            }
        }
    }
}

test "VP8X metadata flags (EXIF, ICCP, ALPH) are surfaced by probe" {
    const info = try webp.probe(&fixtures.lossy_vp8x_alph_32x24_data);
    try testing.expectEqual(@as(u32, 32), info.width);
    try testing.expectEqual(@as(u32, 24), info.height);
    try testing.expectEqual(webp.Format.vp8, info.format);
    try testing.expect(info.has_alpha);
    try testing.expect(info.has_exif);
    try testing.expect(info.has_iccp);
    try testing.expect(!info.has_animation);
}

// ---- Inlined from tests/fuzz.zig ----

var g_fuzz_scratch: [256 * 1024]u8 align(16) = undefined;
var g_fuzz_out: [128 * 128 * 4]u8 = undefined;

fn tryDecodeSafely(data: []const u8, scratch_cap: usize) void {
    var scratch = webp.ScratchArena.init(g_fuzz_scratch[0..scratch_cap]);
    const info = webp.probeWithLimit(data, 128) catch return;
    const stride: usize = info.width * 4;
    const needed: usize = info.height * stride;
    if (needed > g_fuzz_out.len) return;
    _ = webp.decodeRgba(data, &scratch, g_fuzz_out[0..needed], stride, .{ .max_dim = 128 }) catch {};
    // Arena must ALWAYS be fully rewound after decode returns (ok or err).
    std.debug.assert(scratch.offset == 0);
}

test "fuzz: all prefix truncations of every golden VP8L/VP8/VP8X stream" {
    for (fixtures.cases) |tc| {
        // Test every byte prefix from 0 up to len - 1.
        for (0..tc.data.len) |trunc_len| {
            tryDecodeSafely(tc.data[0..trunc_len], g_fuzz_scratch.len);
        }
    }
}

test "fuzz: deterministic bit-flip mutations across all golden seeds" {
    var prng = std.Random.DefaultPrng.init(0x5241385F57454250);
    const rng = prng.random();
    var mut_buf: [8192]u8 = undefined;

    for (fixtures.cases) |tc| {
        if (tc.data.len > mut_buf.len) continue;
        // 120 mutated variants per seed (~1,680 malformed decodes).
        for (0..120) |_| {
            @memcpy(mut_buf[0..tc.data.len], tc.data);
            const flips = 1 + rng.uintLessThan(usize, 6);
            for (0..flips) |_| {
                const idx = rng.uintLessThan(usize, tc.data.len);
                const mask: u8 = @as(u8, 1) << rng.int(u3);
                mut_buf[idx] ^= mask;
            }
            // Occasionally also truncate mutated stream.
            const len = if (rng.boolean())
                rng.uintAtMost(usize, tc.data.len)
            else
                tc.data.len;
            tryDecodeSafely(mut_buf[0..len], g_fuzz_scratch.len);
        }
    }
}

test "fuzz: random garbage and RIFF/WEBP-framed random VP8, VP8L, VP8X payloads" {
    var prng = std.Random.DefaultPrng.init(0xDEADBEEF1626CAFE);
    const rng = prng.random();
    var buf: [512]u8 = undefined;

    // 400 completely random byte buffers.
    for (0..400) |_| {
        const len = rng.uintAtMost(usize, buf.len);
        rng.bytes(buf[0..len]);
        tryDecodeSafely(buf[0..len], g_fuzz_scratch.len);
    }

    // 400 RIFF/WEBP-framed random VP8L payloads with valid 5-byte VP8L header.
    for (0..400) |_| {
        const body_len = 5 + rng.uintLessThan(usize, 240);
        const total = 20 + body_len;
        @memcpy(buf[0..4], "RIFF");
        std.mem.writeInt(u32, buf[4..8], @intCast(total - 8), .little);
        @memcpy(buf[8..12], "WEBP");
        @memcpy(buf[12..16], "VP8L");
        std.mem.writeInt(u32, buf[16..20], @intCast(body_len), .little);
        rng.bytes(buf[20..total]);
        buf[20] = 0x2f;
        const w: u32 = 1 + rng.uintLessThan(u32, 32);
        const h: u32 = 1 + rng.uintLessThan(u32, 32);
        const packed_hdr: u32 = (w - 1) | ((h - 1) << 14) | (@as(u32, rng.uintLessThan(u2, 2)) << 28);
        std.mem.writeInt(u32, buf[21..25], packed_hdr, .little);
        tryDecodeSafely(buf[0..total], g_fuzz_scratch.len);
    }

    // 400 RIFF/WEBP-framed random VP8 lossy payloads with valid 10-byte keyframe header.
    for (0..400) |_| {
        const body_len = 16 + rng.uintLessThan(usize, 240);
        const total = 20 + body_len;
        @memcpy(buf[0..4], "RIFF");
        std.mem.writeInt(u32, buf[4..8], @intCast(total - 8), .little);
        @memcpy(buf[8..12], "WEBP");
        @memcpy(buf[12..16], "VP8 ");
        std.mem.writeInt(u32, buf[16..20], @intCast(body_len), .little);
        rng.bytes(buf[20..total]);
        const first_part: u32 = 1 + rng.uintLessThan(u32, @intCast(body_len - 11));
        const tag: u32 = (first_part << 5) | 0x10; // keyframe, version 0, show_frame=1
        buf[20] = @truncate(tag);
        buf[21] = @truncate(tag >> 8);
        buf[22] = @truncate(tag >> 16);
        buf[23] = 0x9d;
        buf[24] = 0x01;
        buf[25] = 0x2a;
        const w: u16 = 1 + rng.uintLessThan(u16, 32);
        const h: u16 = 1 + rng.uintLessThan(u16, 32);
        std.mem.writeInt(u16, buf[26..28], w, .little);
        std.mem.writeInt(u16, buf[28..30], h, .little);
        tryDecodeSafely(buf[0..total], g_fuzz_scratch.len);
    }
}

test "fuzz: bounded scratch exhaustion fails cleanly without leaking offset" {
    const tiny_caps = [_]usize{ 0, 1, 7, 16, 64, 256, 1024, 4096 };
    for (fixtures.cases) |tc| {
        const stride: usize = tc.width * 4;
        const needed: usize = tc.height * stride;
        for (tiny_caps) |cap| {
            var scratch = webp.ScratchArena.init(g_fuzz_scratch[0..cap]);
            const res = webp.decodeRgba(tc.data, &scratch, g_fuzz_out[0..needed], stride, .{});
            if (res) |_| {} else |err| {
                try testing.expect(err == error.ScratchExhausted);
            }
            try testing.expectEqual(@as(usize, 0), scratch.offset);
        }
    }
}

test "fuzz: invalid output stride, buffer size, and crop regions fail closed" {
    var scratch = webp.ScratchArena.init(&g_fuzz_scratch);
    const data = &fixtures.lossless_6x3_data;

    try testing.expectError(error.InvalidStride, webp.decodeRgba(data, &scratch, g_fuzz_out[0..72], 23, .{}));
    try testing.expectError(error.OutputBufferTooSmall, webp.decodeRgba(data, &scratch, g_fuzz_out[0..71], 24, .{}));
    try testing.expectError(error.InvalidRegion, webp.decodeRgba(data, &scratch, g_fuzz_out[0..72], 24, .{
        .region = .{ .x = 0, .y = 0, .width = 0, .height = 2 },
    }));
    try testing.expectError(error.InvalidRegion, webp.decodeRgba(data, &scratch, g_fuzz_out[0..72], 24, .{
        .region = .{ .x = 5, .y = 0, .width = 2, .height = 2 },
    }));
    try testing.expectError(error.InvalidRegion, webp.decodeRgba(data, &scratch, g_fuzz_out[0..72], 24, .{
        .region = .{ .x = std.math.maxInt(u32), .y = 0, .width = 1, .height = 1 },
    }));
    try testing.expectEqual(@as(usize, 0), scratch.offset);
}

// ---- Inlined from tests/adversarial_oom.zig ----

var g_adv_scratch: [256 * 1024]u8 align(16) = undefined;
var g_adv_out: [64 * 64 * 4]u8 = undefined;

test "adversarial: huge VP8X, VP8L, VP8 dimension headers and RIFF length bombs rejected" {
    var scratch = webp.ScratchArena.init(&g_adv_scratch);

    // 1. VP8X claiming 16,777,216 x 16,777,216 canvas (max 24-bit dims).
    const vp8x_bomb = [_]u8{
        'R', 'I', 'F', 'F', 22,  0,   0,   0,
        'W', 'E', 'B', 'P', 'V', 'P', '8', 'X',
        10, 0, 0, 0, 0x10, 0x00, 0x00, 0x00, // alpha flag set
        0xFF, 0xFF, 0xFF, // canvas width - 1 = 16,777,215
        0xFF, 0xFF, 0xFF, // canvas height - 1 = 16,777,215
    };
    try testing.expect(std.meta.isError(webp.probeWithLimit(&vp8x_bomb, 1024)));
    try testing.expect(std.meta.isError(webp.decodeRgba(&vp8x_bomb, &scratch, &g_adv_out, 64 * 4, .{ .max_dim = 64 })));
    try testing.expectEqual(@as(usize, 0), scratch.offset);

    // 2. VP8L claiming 16,384 x 16,384 lossless canvas (1 GiB RGBA).
    const vp8l_bomb = [_]u8{
        'R', 'I', 'F', 'F', 17,  0,   0,   0,
        'W', 'E', 'B', 'P', 'V', 'P', '8', 'L',
        5, 0, 0, 0, 0x2F, // VP8L signature
        0xFF, 0xFF, 0xFF, 0x0F, // w-1 = 16383, h-1 = 16383
    };
    try testing.expect(std.meta.isError(webp.probeWithLimit(&vp8l_bomb, 1024)));
    try testing.expect(std.meta.isError(webp.decodeRgba(&vp8l_bomb, &scratch, &g_adv_out, 64 * 4, .{ .max_dim = 64 })));
    try testing.expectEqual(@as(usize, 0), scratch.offset);

    // 3. VP8 lossy keyframe claiming 16,383 x 16,383.
    const vp8_bomb = [_]u8{
        'R', 'I', 'F', 'F', 22,  0,   0,   0,
        'W', 'E', 'B', 'P', 'V', 'P', '8', ' ',
        10,  0,   0,   0,
        0x10, 0x00, 0x00, // keyframe tag (bit 0 = 0)
        0x9D, 0x01, 0x2A, // VP8 start code
        0xFF, 0x3F, // width = 16383
        0xFF, 0x3F, // height = 16383
    };
    try testing.expect(std.meta.isError(webp.probeWithLimit(&vp8_bomb, 1024)));
    try testing.expect(std.meta.isError(webp.decodeRgba(&vp8_bomb, &scratch, &g_adv_out, 64 * 4, .{ .max_dim = 64 })));
    try testing.expectEqual(@as(usize, 0), scratch.offset);

    // 4. RIFF chunk claiming 0xFFFF_FFFF byte payload (integer overflow guard).
    const riff_overflow = [_]u8{
        'R',  'I',  'F',  'F',  0xFF, 0xFF, 0xFF, 0xFF,
        'W',  'E',  'B',  'P',  'V',  'P',  '8',  'L',
        0xFF, 0xFF, 0xFF, 0x7F, 0x2F, 0x00, 0x00, 0x00,
        0x00,
    };
    try testing.expect(std.meta.isError(webp.decodeRgba(&riff_overflow, &scratch, &g_adv_out, 64 * 4, .{ .max_dim = 64 })));
    try testing.expectEqual(@as(usize, 0), scratch.offset);
}

test "adversarial: VP8L recursive transform flood, invalid color-cache bits, and corrupt ALPH" {
    var scratch = webp.ScratchArena.init(&g_adv_scratch);

    // 1. VP8L with 64 consecutive transform-present '1' bits (must cap transform count cleanly).
    var xform_flood: [40]u8 = @splat(0xFF);
    @memcpy(xform_flood[0..4], "RIFF");
    std.mem.writeInt(u32, xform_flood[4..8], 32, .little);
    @memcpy(xform_flood[8..12], "WEBP");
    @memcpy(xform_flood[12..16], "VP8L");
    std.mem.writeInt(u32, xform_flood[16..20], 20, .little);
    xform_flood[20] = 0x2F;
    // 8x8 image: w-1 = 7, h-1 = 7.
    std.mem.writeInt(u32, xform_flood[21..25], 7 | (7 << 14), .little);
    try testing.expect(std.meta.isError(webp.decodeRgba(&xform_flood, &scratch, &g_adv_out, 8 * 4, .{ .max_dim = 64 })));
    try testing.expectEqual(@as(usize, 0), scratch.offset);

    // 2. VP8X + compressed ALPH chunk with truncated/corrupt VP8L alpha payload.
    const alph_bomb = [_]u8{
        'R', 'I', 'F', 'F', 44,   0,    0,    0,
        'W', 'E', 'B', 'P', 'V',  'P',  '8',  'X',
        10,  0,   0,   0,   0x10, 0x00, 0x00, 0x00,
        7,   0,   0,   7,   0, 0, // 8x8 canvas
        'A', 'L', 'P', 'H', 4, 0,
        0,   0,
        0x01, 0xFF, 0xFF, 0xFF, // lossless alpha compression + corrupt bits
        'V',  'P',  '8',  ' ',
        4,    0,    0,    0,
        0x00, 0x00, 0x00, 0x00,
    };
    try testing.expect(std.meta.isError(webp.decodeRgba(&alph_bomb, &scratch, &g_adv_out, 8 * 4, .{ .max_dim = 64 })));
    try testing.expectEqual(@as(usize, 0), scratch.offset);
}

test "OOM resilience: tight scratch-budget sweep across all golden WebP cases recovers cleanly" {
    const tight_budgets = [_]usize{ 0, 1, 16, 64, 256, 1024, 4096, 8192 };

    for (fixtures.cases) |tc| {
        const info = try webp.probeWithLimit(tc.data, 64);
        const stride: usize = info.width * 4;
        const needed: usize = info.height * stride;
        if (needed > g_adv_out.len) continue;

        for (tight_budgets) |cap| {
            var tight = webp.ScratchArena.init(g_adv_scratch[0..cap]);
            _ = webp.decodeRgba(tc.data, &tight, g_adv_out[0..needed], stride, .{ .max_dim = 64 }) catch {};
            try testing.expectEqual(@as(usize, 0), tight.offset);
        }

        // Full-budget decode on the same backing buffer MUST succeed cleanly afterwards.
        var ok = webp.ScratchArena.init(&g_adv_scratch);
        _ = try webp.decodeRgba(tc.data, &ok, g_adv_out[0..needed], stride, .{ .max_dim = 64 });
        try testing.expectEqual(@as(usize, 0), ok.offset);
    }
}
