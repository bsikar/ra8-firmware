//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Minimal zero-heap baseline DCT JFIF/JPEG encoder (ITU-T T.81) supporting
//! both 8-bit grayscale and RGB888 -> YCbCr 4:2:0 color encoding.
//!
//! Features:
//! - Emits standards-compliant `SOI`, `APP0` (JFIF 1.01), `DQT`, `SOF0`,
//!   `DHT` (Annex K Huffman tables), `SOS`, byte-stuffed entropy stream, and `EOI`
//! - Pure integer separable 8×8 FDCT (comptime Q13 cosine matrix, zero runtime float/`libm`)
//! - Strict bounded output slice (`error.BufferTooSmall`, never overflows)
//! - Clean edge-pixel replication for non-multiple-of-8/16 image dimensions

const std = @import("std");

/// Errors produced by `jpeg_encoder`.
pub const Error = error{
    InvalidDimensions,
    InvalidQuality,
    BufferTooSmall,
    SourceTooSmall,
};

/// Standard Annex K luminance quantization table (quality 50 baseline).
const std_luma_qtable: [64]u8 = .{
    16, 11, 10, 16, 24,  40,  51,  61,
    12, 12, 14, 19, 26,  58,  60,  55,
    14, 13, 16, 24, 40,  57,  69,  56,
    14, 17, 22, 29, 51,  87,  80,  62,
    18, 22, 37, 56, 68,  109, 103, 77,
    24, 35, 55, 64, 81,  104, 113, 92,
    49, 64, 78, 87, 103, 121, 120, 101,
    72, 92, 95, 98, 112, 100, 103, 99,
};

/// Standard Annex K chrominance quantization table (quality 50 baseline).
const std_chroma_qtable: [64]u8 = .{
    17, 18, 24, 47, 99, 99, 99, 99,
    18, 21, 26, 66, 99, 99, 99, 99,
    24, 26, 56, 99, 99, 99, 99, 99,
    47, 66, 99, 99, 99, 99, 99, 99,
    99, 99, 99, 99, 99, 99, 99, 99,
    99, 99, 99, 99, 99, 99, 99, 99,
    99, 99, 99, 99, 99, 99, 99, 99,
    99, 99, 99, 99, 99, 99, 99, 99,
};

/// Zig-zag traversal indices from natural 8×8 order to JPEG coefficient order.
const zigzag: [64]u8 = .{
    0,  1,  8,  16, 9,  2,  3,  10,
    17, 24, 32, 25, 18, 11, 4,  5,
    12, 19, 26, 33, 40, 48, 41, 34,
    27, 20, 13, 6,  7,  14, 21, 28,
    35, 42, 49, 56, 57, 50, 43, 36,
    29, 22, 15, 23, 30, 37, 44, 51,
    58, 59, 52, 45, 38, 31, 39, 46,
    53, 60, 61, 54, 47, 55, 62, 63,
};

/// Comptime Q13 orthonormal 1D DCT basis matrix `C[u][x] = round(alpha(u) * cos((2x+1)*u*pi/16) * 8192)`.
/// Zero runtime floating-point or `libm` dependency.
const dct_basis_q13: [8][8]i32 = blk: {
    @setEvalBranchQuota(10_000);
    var m: [8][8]i32 = undefined;
    for (0..8) |u| {
        const alpha: f64 = if (u == 0) @sqrt(1.0 / 8.0) else @sqrt(2.0 / 8.0);
        for (0..8) |x| {
            const angle: f64 = (@as(f64, @floatFromInt(2 * x + 1)) * @as(f64, @floatFromInt(u)) * std.math.pi) / 16.0;
            m[u][x] = @intFromFloat(@round(alpha * @cos(angle) * 8192.0));
        }
    }
    break :blk m;
};

// ITU-T T.81 Annex K standard Huffman tables.
const dc_luma_bits = [16]u8{ 0, 1, 5, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0 };
const dc_luma_vals = [_]u8{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 };

const dc_chroma_bits = [16]u8{ 0, 3, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0 };
const dc_chroma_vals = [_]u8{ 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11 };

const ac_luma_bits = [16]u8{ 0, 2, 1, 3, 3, 2, 4, 3, 5, 5, 4, 4, 0, 0, 1, 125 };
const ac_luma_vals = [_]u8{
    0x01, 0x02, 0x03, 0x00, 0x04, 0x11, 0x05, 0x12, 0x21, 0x31, 0x41, 0x06, 0x13, 0x51, 0x61, 0x07,
    0x22, 0x71, 0x14, 0x32, 0x81, 0x91, 0xa1, 0x08, 0x23, 0x42, 0xb1, 0xc1, 0x15, 0x52, 0xd1, 0xf0,
    0x24, 0x33, 0x62, 0x72, 0x82, 0x09, 0x0a, 0x16, 0x17, 0x18, 0x19, 0x1a, 0x25, 0x26, 0x27, 0x28,
    0x29, 0x2a, 0x34, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3a, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48, 0x49,
    0x4a, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5a, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68, 0x69,
    0x6a, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79, 0x7a, 0x83, 0x84, 0x85, 0x86, 0x87, 0x88, 0x89,
    0x8a, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9a, 0xa2, 0xa3, 0xa4, 0xa5, 0xa6, 0xa7,
    0xa8, 0xa9, 0xaa, 0xb2, 0xb3, 0xb4, 0xb5, 0xb6, 0xb7, 0xb8, 0xb9, 0xba, 0xc2, 0xc3, 0xc4, 0xc5,
    0xc6, 0xc7, 0xc8, 0xc9, 0xca, 0xd2, 0xd3, 0xd4, 0xd5, 0xd6, 0xd7, 0xd8, 0xd9, 0xda, 0xe1, 0xe2,
    0xe3, 0xe4, 0xe5, 0xe6, 0xe7, 0xe8, 0xe9, 0xea, 0xf1, 0xf2, 0xf3, 0xf4, 0xf5, 0xf6, 0xf7, 0xf8,
    0xf9, 0xfa,
};

const ac_chroma_bits = [16]u8{ 0, 2, 1, 2, 4, 4, 3, 4, 7, 5, 4, 4, 0, 1, 2, 119 };
const ac_chroma_vals = [_]u8{
    0x00, 0x01, 0x02, 0x03, 0x11, 0x04, 0x05, 0x21, 0x31, 0x06, 0x12, 0x41, 0x51, 0x07, 0x61, 0x71,
    0x13, 0x22, 0x32, 0x81, 0x08, 0x14, 0x42, 0x91, 0xa1, 0xb1, 0xc1, 0x09, 0x23, 0x33, 0x52, 0xf0,
    0x15, 0x62, 0x72, 0xd1, 0x0a, 0x16, 0x24, 0x34, 0xe1, 0x25, 0xf1, 0x17, 0x18, 0x19, 0x1a, 0x26,
    0x27, 0x28, 0x29, 0x2a, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3a, 0x43, 0x44, 0x45, 0x46, 0x47, 0x48,
    0x49, 0x4a, 0x53, 0x54, 0x55, 0x56, 0x57, 0x58, 0x59, 0x5a, 0x63, 0x64, 0x65, 0x66, 0x67, 0x68,
    0x69, 0x6a, 0x73, 0x74, 0x75, 0x76, 0x77, 0x78, 0x79, 0x7a, 0x82, 0x83, 0x84, 0x85, 0x86, 0x87,
    0x88, 0x89, 0x8a, 0x92, 0x93, 0x94, 0x95, 0x96, 0x97, 0x98, 0x99, 0x9a, 0xa2, 0xa3, 0xa4, 0xa5,
    0xa6, 0xa7, 0xa8, 0xa9, 0xaa, 0xb2, 0xb3, 0xb4, 0xb5, 0xb6, 0xb7, 0xb8, 0xb9, 0xba, 0xc2, 0xc3,
    0xc4, 0xc5, 0xc6, 0xc7, 0xc8, 0xc9, 0xca, 0xd2, 0xd3, 0xd4, 0xd5, 0xd6, 0xd7, 0xd8, 0xd9, 0xda,
    0xe2, 0xe3, 0xe4, 0xe5, 0xe6, 0xe7, 0xe8, 0xe9, 0xea, 0xf2, 0xf3, 0xf4, 0xf5, 0xf6, 0xf7, 0xf8,
    0xf9, 0xfa,
};

const HuffCode = struct {
    code: u16 = 0,
    len: u5 = 0,
};

const HuffTable = [256]HuffCode;

fn buildHuffTable(comptime bits: [16]u8, comptime vals: []const u8) HuffTable {
    @setEvalBranchQuota(10_000);
    var table: HuffTable = @splat(.{});
    var code: u16 = 0;
    var val_idx: usize = 0;
    for (0..16) |len_idx| {
        const count = bits[len_idx];
        var j: usize = 0;
        while (j < count) : (j += 1) {
            const sym = vals[val_idx];
            table[sym] = .{ .code = code, .len = @intCast(len_idx + 1) };
            code += 1;
            val_idx += 1;
        }
        code <<= 1;
    }
    return table;
}

const dc_luma_huff: HuffTable = buildHuffTable(dc_luma_bits, &dc_luma_vals);
const dc_chroma_huff: HuffTable = buildHuffTable(dc_chroma_bits, &dc_chroma_vals);
const ac_luma_huff: HuffTable = buildHuffTable(ac_luma_bits, &ac_luma_vals);
const ac_chroma_huff: HuffTable = buildHuffTable(ac_chroma_bits, &ac_chroma_vals);

/// Encode an 8-bit grayscale image (`width × height`) as a baseline JFIF/JPEG into `out`.
/// Returns the exact number of bytes written.
pub fn encodeGrayscale(
    luma: []const u8,
    width: u16,
    height: u16,
    stride: usize,
    quality: u8,
    out: []u8,
) Error!usize {
    if (width == 0 or height == 0) return error.InvalidDimensions;
    if (quality == 0 or quality > 100) return error.InvalidQuality;
    const rows_bytes = std.math.mul(usize, @as(usize, height) - 1, stride) catch return error.SourceTooSmall;
    const needed = std.math.add(usize, rows_bytes, width) catch return error.SourceTooSmall;
    if (stride < width or luma.len < needed) return error.SourceTooSmall;

    const qt_y = scaleQTable(std_luma_qtable, quality);
    var w = BitWriter{ .buf = out };

    try writeSoiApp0(&w);
    try writeDqt(&w, 0, &qt_y);
    try writeSof0Gray(&w, width, height);
    try writeDht(&w, 0x00, &dc_luma_bits, &dc_luma_vals);
    try writeDht(&w, 0x10, &ac_luma_bits, &ac_luma_vals);
    try writeSosGray(&w);

    var prev_dc: i16 = 0;
    var block: [64]i32 = undefined;
    var by: usize = 0;
    while (by < height) : (by += 8) {
        var bx: usize = 0;
        while (bx < width) : (bx += 8) {
            for (0..8) |dy| {
                const sy = @min(by + dy, height - 1);
                const row = luma[sy * stride ..];
                for (0..8) |dx| {
                    const sx = @min(bx + dx, width - 1);
                    block[dy * 8 + dx] = @as(i32, row[sx]) - 128;
                }
            }
            try encodeBlock(&w, &block, &qt_y, &dc_luma_huff, &ac_luma_huff, &prev_dc);
        }
    }

    try w.flushBits();
    try w.writeBytes(&.{ 0xFF, 0xD9 }); // EOI
    return w.pos;
}

/// Encode an RGB888 image (`width × height`, 3 bytes/pixel) as a baseline YCbCr 4:2:0 JFIF/JPEG into `out`.
/// Returns the exact number of bytes written.
pub fn encodeRgbYCbCr420(
    rgb: []const u8,
    width: u16,
    height: u16,
    rgb_stride: usize,
    quality: u8,
    out: []u8,
) Error!usize {
    if (width == 0 or height == 0) return error.InvalidDimensions;
    if (quality == 0 or quality > 100) return error.InvalidQuality;
    const row_min = @as(usize, width) * 3;
    if (rgb_stride < row_min) return error.SourceTooSmall;
    const rows_bytes = std.math.mul(usize, @as(usize, height) - 1, rgb_stride) catch return error.SourceTooSmall;
    const needed = std.math.add(usize, rows_bytes, row_min) catch return error.SourceTooSmall;
    if (rgb.len < needed) return error.SourceTooSmall;

    const qt_y = scaleQTable(std_luma_qtable, quality);
    const qt_c = scaleQTable(std_chroma_qtable, quality);
    var w = BitWriter{ .buf = out };

    try writeSoiApp0(&w);
    try writeDqt(&w, 0, &qt_y);
    try writeDqt(&w, 1, &qt_c);
    try writeSof0YCbCr420(&w, width, height);
    try writeDht(&w, 0x00, &dc_luma_bits, &dc_luma_vals);
    try writeDht(&w, 0x10, &ac_luma_bits, &ac_luma_vals);
    try writeDht(&w, 0x01, &dc_chroma_bits, &dc_chroma_vals);
    try writeDht(&w, 0x11, &ac_chroma_bits, &ac_chroma_vals);
    try writeSosYCbCr(&w);

    var dc_y: i16 = 0;
    var dc_cb: i16 = 0;
    var dc_cr: i16 = 0;
    var y_mcu: [256]i32 = undefined;
    var cb_block: [64]i32 = undefined;
    var cr_block: [64]i32 = undefined;
    var y_sub: [64]i32 = undefined;

    var my: usize = 0;
    while (my < height) : (my += 16) {
        var mx: usize = 0;
        while (mx < width) : (mx += 16) {
            @memset(&cb_block, 0);
            @memset(&cr_block, 0);

            for (0..16) |dy| {
                const sy = @min(my + dy, height - 1);
                const row = rgb[sy * rgb_stride ..];
                for (0..16) |dx| {
                    const sx = @min(mx + dx, width - 1);
                    const r: i32 = row[sx * 3 + 0];
                    const g: i32 = row[sx * 3 + 1];
                    const b: i32 = row[sx * 3 + 2];
                    // ITU-R BT.601 full-range JPEG YCbCr shifted to [-128..+127].
                    const y_val: i32 = ((77 * r + 150 * g + 29 * b + 128) >> 8) - 128;
                    const cb_val: i32 = (-43 * r - 85 * g + 128 * b + 128) >> 8;
                    const cr_val: i32 = (128 * r - 107 * g - 21 * b + 128) >> 8;
                    y_mcu[dy * 16 + dx] = std.math.clamp(y_val, -128, 127);
                    const c_idx = (dy >> 1) * 8 + (dx >> 1);
                    cb_block[c_idx] += std.math.clamp(cb_val, -128, 127);
                    cr_block[c_idx] += std.math.clamp(cr_val, -128, 127);
                }
            }

            // Average 2×2 chroma quads.
            for (0..64) |i| {
                cb_block[i] = @divTrunc(cb_block[i], 4);
                cr_block[i] = @divTrunc(cr_block[i], 4);
            }

            // Emit 4 luminance 8×8 sub-blocks (TL, TR, BL, BR).
            const sub_offsets = [4][2]usize{ .{ 0, 0 }, .{ 8, 0 }, .{ 0, 8 }, .{ 8, 8 } };
            for (sub_offsets) |off| {
                for (0..8) |dy| {
                    for (0..8) |dx| {
                        y_sub[dy * 8 + dx] = y_mcu[(off[1] + dy) * 16 + (off[0] + dx)];
                    }
                }
                try encodeBlock(&w, &y_sub, &qt_y, &dc_luma_huff, &ac_luma_huff, &dc_y);
            }
            try encodeBlock(&w, &cb_block, &qt_c, &dc_chroma_huff, &ac_chroma_huff, &dc_cb);
            try encodeBlock(&w, &cr_block, &qt_c, &dc_chroma_huff, &ac_chroma_huff, &dc_cr);
        }
    }

    try w.flushBits();
    try w.writeBytes(&.{ 0xFF, 0xD9 }); // EOI
    return w.pos;
}

/// Compute standard IJG quality-scaled quantization table (`quality` in `1..100`).
fn scaleQTable(base: [64]u8, quality: u8) [64]u8 {
    const scale: u32 = if (quality < 50)
        @divTrunc(5000, @as(u32, quality))
    else
        200 - (@as(u32, quality) * 2);

    var out: [64]u8 = undefined;
    for (0..64) |i| {
        const q = (@as(u32, base[i]) * scale + 50) / 100;
        out[i] = @intCast(std.math.clamp(q, 1, 255));
    }
    return out;
}

/// Separable integer 8×8 forward DCT (`Q13` rows then `Q13` cols).
fn fdct8x8(input: *const [64]i32, output: *[64]i32) void {
    var tmp: [64]i32 = undefined;
    // Pass 1: horizontal 1D DCT.
    for (0..8) |row| {
        for (0..8) |u| {
            var sum: i64 = 0;
            for (0..8) |x| {
                sum += @as(i64, input[row * 8 + x]) * @as(i64, dct_basis_q13[u][x]);
            }
            tmp[row * 8 + u] = @intCast(@divTrunc(sum, 1024)); // keep Q3 precision
        }
    }
    // Pass 2: vertical 1D DCT.
    for (0..8) |col| {
        for (0..8) |v| {
            var sum: i64 = 0;
            for (0..8) |y| {
                sum += @as(i64, tmp[y * 8 + col]) * @as(i64, dct_basis_q13[v][y]);
            }
            // Total scale was Q13 * Q13 / 1024 = 2^16; round to integer DCT coefficient.
            output[v * 8 + col] = @intCast(@divTrunc(sum, 65536));
        }
    }
}

fn encodeBlock(
    w: *BitWriter,
    samples: *const [64]i32,
    qtable: *const [64]u8,
    dc_huff: *const HuffTable,
    ac_huff: *const HuffTable,
    prev_dc: *i16,
) Error!void {
    var dct: [64]i32 = undefined;
    fdct8x8(samples, &dct);

    var zz: [64]i16 = undefined;
    for (0..64) |i| {
        const nat = zigzag[i];
        const q: i32 = qtable[nat];
        const coeff = dct[nat];
        const quantized: i32 = if (coeff >= 0)
            @divTrunc(coeff + @divTrunc(q, 2), q)
        else
            @divTrunc(coeff - @divTrunc(q, 2), q);
        zz[i] = @intCast(std.math.clamp(quantized, -1023, 1023));
    }

    // Encode DC differential.
    const dc_diff: i16 = zz[0] - prev_dc.*;
    prev_dc.* = zz[0];
    const dc_cat = magnitudeCategory(dc_diff);
    try w.writeBits(dc_huff[dc_cat].code, dc_huff[dc_cat].len);
    if (dc_cat > 0) {
        try w.writeBits(encodeMagnitude(dc_diff, dc_cat), dc_cat);
    }

    // Encode AC coefficients with RLE (ZRL=0xF0, EOB=0x00).
    var last_nz: usize = 0;
    var i: usize = 63;
    while (i >= 1) : (i -= 1) {
        if (zz[i] != 0) {
            last_nz = i;
            break;
        }
    }

    var zero_run: u8 = 0;
    var k: usize = 1;
    while (k <= last_nz) : (k += 1) {
        const v = zz[k];
        if (v == 0) {
            zero_run += 1;
            continue;
        }
        while (zero_run >= 16) {
            try w.writeBits(ac_huff[0xF0].code, ac_huff[0xF0].len);
            zero_run -= 16;
        }
        const cat = magnitudeCategory(v);
        const sym: u8 = (zero_run << 4) | @as(u8, cat);
        try w.writeBits(ac_huff[sym].code, ac_huff[sym].len);
        try w.writeBits(encodeMagnitude(v, cat), cat);
        zero_run = 0;
    }

    if (last_nz < 63) {
        try w.writeBits(ac_huff[0x00].code, ac_huff[0x00].len); // EOB
    }
}

fn magnitudeCategory(v: i16) u5 {
    var abs_v: u16 = @intCast(@abs(v));
    var cat: u5 = 0;
    while (abs_v > 0) : (abs_v >>= 1) cat += 1;
    return cat;
}

fn encodeMagnitude(v: i16, cat: u5) u16 {
    if (v >= 0) return @intCast(v);
    const mask: u16 = (@as(u16, 1) << @as(u4, @intCast(cat))) - 1;
    const abs_v: u16 = @intCast(-v);
    return (~abs_v) & mask;
}

const BitWriter = struct {
    buf: []u8,
    pos: usize = 0,
    bit_buf: u32 = 0,
    bit_count: u6 = 0,

    fn writeByteRaw(self: *BitWriter, b: u8) Error!void {
        if (self.pos >= self.buf.len) return error.BufferTooSmall;
        self.buf[self.pos] = b;
        self.pos += 1;
    }

    fn writeBytes(self: *BitWriter, bytes: []const u8) Error!void {
        if (self.pos + bytes.len > self.buf.len) return error.BufferTooSmall;
        @memcpy(self.buf[self.pos..][0..bytes.len], bytes);
        self.pos += bytes.len;
    }

    fn writeU16Be(self: *BitWriter, v: u16) Error!void {
        try self.writeByteRaw(@truncate(v >> 8));
        try self.writeByteRaw(@truncate(v));
    }

    fn writeBits(self: *BitWriter, bits: u16, count: u5) Error!void {
        if (count == 0) return;
        const shift_amt: u5 = count;
        self.bit_buf = (self.bit_buf << shift_amt) | (@as(u32, bits) & ((@as(u32, 1) << shift_amt) - 1));
        self.bit_count += count;
        while (self.bit_count >= 8) {
            self.bit_count -= 8;
            const out_byte: u8 = @truncate(self.bit_buf >> @as(u5, @intCast(self.bit_count)));
            try self.writeByteRaw(out_byte);
            if (out_byte == 0xFF) {
                try self.writeByteRaw(0x00); // JPEG byte stuffing
            }
        }
    }

    fn flushBits(self: *BitWriter) Error!void {
        if (self.bit_count > 0) {
            const pad: u4 = @intCast(8 - self.bit_count);
            try self.writeBits((@as(u16, 1) << pad) - 1, pad);
        }
    }
};

fn writeSoiApp0(w: *BitWriter) Error!void {
    try w.writeBytes(&.{
        0xFF, 0xD8, // SOI
        0xFF, 0xE0, // APP0
        0x00, 0x10, // length = 16
        'J',  'F',
        'I',  'F',
        0x00,
        0x01, 0x01, // JFIF 1.01
        0x00, // units: aspect ratio
        0x00, 0x01, // Xdensity = 1
        0x00, 0x01, // Ydensity = 1
        0x00, 0x00, // no thumbnail
    });
}

fn writeDqt(w: *BitWriter, table_id: u8, qtable: *const [64]u8) Error!void {
    try w.writeBytes(&.{ 0xFF, 0xDB, 0x00, 67, table_id });
    var zz_q: [64]u8 = undefined;
    for (0..64) |i| zz_q[i] = qtable[zigzag[i]];
    try w.writeBytes(&zz_q);
}

fn writeSof0Gray(w: *BitWriter, width: u16, height: u16) Error!void {
    try w.writeBytes(&.{ 0xFF, 0xC0, 0x00, 11, 8 });
    try w.writeU16Be(height);
    try w.writeU16Be(width);
    try w.writeBytes(&.{
        1, // 1 component (grayscale)
        1, 0x11, 0, // ID=1, H=1 V=1, QTable=0
    });
}

fn writeSof0YCbCr420(w: *BitWriter, width: u16, height: u16) Error!void {
    try w.writeBytes(&.{ 0xFF, 0xC0, 0x00, 17, 8 });
    try w.writeU16Be(height);
    try w.writeU16Be(width);
    try w.writeBytes(&.{
        3, // 3 components (YCbCr 4:2:0)
        1, 0x22, 0, // Y:  H=2 V=2, QTable=0
        2, 0x11, 1, // Cb: H=1 V=1, QTable=1
        3, 0x11, 1, // Cr: H=1 V=1, QTable=1
    });
}

fn writeDht(w: *BitWriter, class_and_id: u8, bits: *const [16]u8, vals: []const u8) Error!void {
    const seg_len: u16 = @intCast(2 + 1 + 16 + vals.len);
    try w.writeBytes(&.{ 0xFF, 0xC4 });
    try w.writeU16Be(seg_len);
    try w.writeByteRaw(class_and_id);
    try w.writeBytes(bits);
    try w.writeBytes(vals);
}

fn writeSosGray(w: *BitWriter) Error!void {
    try w.writeBytes(&.{
        0xFF, 0xDA, 0x00, 8,
        1, // 1 component
        1, 0x00, // Y: DC=0 AC=0
        0, 63, 0, // Ss=0, Se=63, Ah/Al=0
    });
}

fn writeSosYCbCr(w: *BitWriter) Error!void {
    try w.writeBytes(&.{
        0xFF, 0xDA, 0x00, 12,
        3, // 3 components
        1, 0x00, // Y:  DC=0 AC=0
        2, 0x11, // Cb: DC=1 AC=1
        3, 0x11, // Cr: DC=1 AC=1
        0, 63,
        0,
    });
}

fn crc32(data: []const u8) u32 {
    var crc: u32 = 0xFFFF_FFFF;
    for (data) |byte| {
        crc ^= byte;
        var bit: u8 = 0;
        while (bit < 8) : (bit += 1) {
            const mask: u32 = @bitCast(-%@as(i32, @intCast(crc & 1)));
            crc = (crc >> 1) ^ (0xEDB8_8320 & mask);
        }
    }
    return crc ^ 0xFFFF_FFFF;
}

const ParsedJpegSummary = struct {
    has_app0: bool = false,
    dqt_count: u8 = 0,
    dht_count: u8 = 0,
    has_sof0: bool = false,
    has_sos: bool = false,
    has_eoi: bool = false,
    sof_width: u16 = 0,
    sof_height: u16 = 0,
    sof_components: u8 = 0,
};

fn validateJpegStructure(bytes: []const u8) !ParsedJpegSummary {
    if (bytes.len < 4 or bytes[0] != 0xFF or bytes[1] != 0xD8) return error.BadSoi;
    var summary = ParsedJpegSummary{};
    var pos: usize = 2;
    while (pos + 1 < bytes.len) {
        if (bytes[pos] != 0xFF) return error.BadMarker;
        const marker = bytes[pos + 1];
        pos += 2;
        if (marker == 0xD9) {
            summary.has_eoi = true;
            break;
        }
        if (pos + 2 > bytes.len) return error.TruncatedMarker;
        const seg_len = std.mem.readInt(u16, bytes[pos..][0..2], .big);
        if (seg_len < 2 or pos + seg_len > bytes.len) return error.BadSegLen;
        switch (marker) {
            0xE0 => summary.has_app0 = true,
            0xDB => summary.dqt_count += 1,
            0xC4 => summary.dht_count += 1,
            0xC0 => {
                summary.has_sof0 = true;
                summary.sof_height = std.mem.readInt(u16, bytes[pos + 3 ..][0..2], .big);
                summary.sof_width = std.mem.readInt(u16, bytes[pos + 5 ..][0..2], .big);
                summary.sof_components = bytes[pos + 7];
            },
            0xDA => {
                summary.has_sos = true;
                pos += seg_len;
                // Scan entropy data for EOI (skipping stuffed 0xFF 0x00).
                while (pos + 1 < bytes.len) : (pos += 1) {
                    if (bytes[pos] == 0xFF) {
                        if (bytes[pos + 1] == 0x00) {
                            pos += 1;
                            continue;
                        }
                        if (bytes[pos + 1] == 0xD9) {
                            summary.has_eoi = true;
                            pos += 2;
                            break;
                        }
                    }
                }
                break;
            },
            else => {},
        }
        pos += seg_len;
    }
    return summary;
}

test "jpeg_encoder emits valid baseline grayscale JFIF with deterministic CRC-32 and quality scaling" {
    const w: u16 = 21; // deliberately non-multiple-of-8 to exercise edge replication
    const h: u16 = 13;
    var img: [w * h]u8 = undefined;
    for (0..h) |y| {
        for (0..w) |x| {
            img[y * w + x] = @intCast(((x * 9 + y * 15) * 255) / ((w - 1) * 9 + (h - 1) * 15));
        }
    }

    var out_hi: [4096]u8 = undefined;
    var out_lo: [4096]u8 = undefined;
    const len_hi = try encodeGrayscale(&img, w, h, w, 90, &out_hi);
    const len_lo = try encodeGrayscale(&img, w, h, w, 20, &out_lo);
    try std.testing.expect(len_hi > len_lo);

    const s = try validateJpegStructure(out_hi[0..len_hi]);
    try std.testing.expect(s.has_app0 and s.has_sof0 and s.has_sos and s.has_eoi);
    try std.testing.expectEqual(@as(u8, 1), s.dqt_count);
    try std.testing.expectEqual(@as(u8, 2), s.dht_count);
    try std.testing.expectEqual(w, s.sof_width);
    try std.testing.expectEqual(h, s.sof_height);
    try std.testing.expectEqual(@as(u8, 1), s.sof_components);

    // Deterministic re-encode matches exact PIL-verified golden length & CRC-32.
    var out_hi2: [4096]u8 = undefined;
    const len_hi2 = try encodeGrayscale(&img, w, h, w, 90, &out_hi2);
    try std.testing.expectEqual(@as(usize, 397), len_hi);
    try std.testing.expectEqual(len_hi, len_hi2);
    try std.testing.expectEqual(@as(u32, 0x0409_4E5A), crc32(out_hi[0..len_hi]));
    try std.testing.expectEqual(crc32(out_hi[0..len_hi]), crc32(out_hi2[0..len_hi2]));

    // Bounded output buffer rejection.
    try std.testing.expectError(error.BufferTooSmall, encodeGrayscale(&img, w, h, w, 80, out_lo[0..32]));
    try std.testing.expectError(error.InvalidQuality, encodeGrayscale(&img, w, h, w, 0, &out_lo));
    try std.testing.expectError(error.InvalidDimensions, encodeGrayscale(&img, 0, h, w, 80, &out_lo));
}

test "jpeg_encoder emits valid YCbCr 4:2:0 color JFIF with all 4 Huffman & 2 quantization tables" {
    const w: u16 = 24;
    const h: u16 = 18; // non-multiple-of-16 MCU edge check
    var rgb: [w * h * 3]u8 = undefined;
    for (0..h) |y| {
        for (0..w) |x| {
            const off = (y * w + x) * 3;
            rgb[off + 0] = @intCast((x * 255) / (w - 1));
            rgb[off + 1] = @intCast((y * 255) / (h - 1));
            rgb[off + 2] = @intCast(255 - ((x * 255) / (w - 1)));
        }
    }

    var out: [8192]u8 = undefined;
    const len = try encodeRgbYCbCr420(&rgb, w, h, w * 3, 80, &out);
    const s = try validateJpegStructure(out[0..len]);
    try std.testing.expect(s.has_app0 and s.has_sof0 and s.has_sos and s.has_eoi);
    try std.testing.expectEqual(@as(u8, 2), s.dqt_count);
    try std.testing.expectEqual(@as(u8, 4), s.dht_count);
    try std.testing.expectEqual(w, s.sof_width);
    try std.testing.expectEqual(h, s.sof_height);
    try std.testing.expectEqual(@as(u8, 3), s.sof_components);
    // Exact PIL-verified golden length & CRC-32.
    try std.testing.expectEqual(@as(usize, 770), len);
    try std.testing.expectEqual(@as(u32, 0xC395_9559), crc32(out[0..len]));

    // Bounded slice guard.
    try std.testing.expectError(error.BufferTooSmall, encodeRgbYCbCr420(&rgb, w, h, w * 3, 80, out[0..100]));
}

test "jpeg_encoder rejects extreme strides, zero dimensions, and invalid quality cleanly" {
    var src: [64]u8 = @splat(128);
    var out: [512]u8 = undefined;
    try std.testing.expectError(error.InvalidDimensions, encodeGrayscale(&src, 0, 8, 8, 80, &out));
    try std.testing.expectError(error.InvalidQuality, encodeGrayscale(&src, 8, 8, 8, 0, &out));
    try std.testing.expectError(error.InvalidQuality, encodeGrayscale(&src, 8, 8, 8, 101, &out));
    try std.testing.expectError(error.SourceTooSmall, encodeGrayscale(&src, 8, 8, std.math.maxInt(usize), 80, &out));
    try std.testing.expectError(error.SourceTooSmall, encodeRgbYCbCr420(&src, 8, 8, std.math.maxInt(usize), 80, &out));
}
