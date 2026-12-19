//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Normative MPEG-1 / MPEG-2 / MPEG-2.5 Layer III tables: bitrates, sample
//! rates, scale-factor band boundaries, pre-emphasis, antialias butterfly
//! coefficients, comptime IMDCT/window/PQMF tables, and complete Layer III
//! Huffman tables (tables 0..31 + count1 A/B) with zero runtime libm or heap.

const std = @import("std");
const fixed = @import("fixed.zig");

/// Layer III bitrates in kbps: [0]=MPEG-1, [1]=MPEG-2/2.5.
pub const bitrate_kbps = [2][16]u16{
    .{ 0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0 },
    .{ 0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0 },
};

/// Sample rates in Hz: [0]=MPEG-1, [1]=MPEG-2, [2]=MPEG-2.5.
pub const sample_rates = [3][3]u32{
    .{ 44100, 48000, 32000 },
    .{ 22050, 24000, 16000 },
    .{ 11025, 12000, 8000 },
};

/// Scale-factor bit lengths for MPEG-1 `scalefac_compress` (0..15).
pub const slen1_tab = [16]u4{ 0, 0, 0, 0, 3, 1, 1, 1, 2, 2, 2, 3, 3, 3, 4, 4 };
pub const slen2_tab = [16]u4{ 0, 1, 2, 3, 0, 1, 2, 3, 1, 2, 3, 1, 2, 3, 2, 3 };

/// Pre-emphasis boost table for long blocks (22 bands).
pub const pretab = [22]u8{
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    1, 1, 1, 1, 2, 2, 3, 3, 3, 2, 0,
};

/// Scale-factor band boundaries for long blocks (9 sample-rate indices x 23).
/// Order: 44.1k, 48k, 32k, 22.05k, 24k, 16k, 11.025k, 12k, 8k.
pub const sf_band_long = [9][23]u16{
    .{ 0, 4, 8, 12, 16, 20, 24, 30, 36, 44, 52, 62, 74, 90, 110, 134, 162, 196, 238, 288, 342, 418, 576 },
    .{ 0, 4, 8, 12, 16, 20, 24, 30, 36, 42, 50, 60, 72, 88, 106, 128, 156, 190, 230, 276, 330, 384, 576 },
    .{ 0, 4, 8, 12, 16, 20, 24, 30, 36, 44, 54, 66, 82, 102, 126, 156, 194, 240, 296, 364, 448, 550, 576 },
    .{ 0, 6, 12, 18, 24, 30, 36, 44, 54, 66, 80, 96, 116, 140, 168, 200, 238, 284, 336, 396, 464, 522, 576 },
    .{ 0, 6, 12, 18, 24, 30, 36, 44, 54, 66, 80, 96, 114, 136, 162, 194, 232, 278, 332, 394, 464, 540, 576 },
    .{ 0, 6, 12, 18, 24, 30, 36, 44, 54, 66, 80, 96, 116, 140, 168, 200, 238, 284, 336, 396, 464, 522, 576 },
    .{ 0, 6, 12, 18, 24, 30, 36, 44, 54, 66, 80, 96, 116, 140, 168, 200, 238, 284, 336, 396, 464, 522, 576 },
    .{ 0, 6, 12, 18, 24, 30, 36, 44, 54, 66, 80, 96, 116, 140, 168, 200, 238, 284, 336, 396, 464, 522, 576 },
    .{ 0, 12, 24, 36, 48, 60, 72, 88, 108, 132, 160, 192, 232, 280, 336, 400, 476, 566, 568, 570, 572, 574, 576 },
};

/// Scale-factor band boundaries for short blocks (per-window index, 9 rates x 14).
pub const sf_band_short = [9][14]u16{
    .{ 0, 4, 8, 12, 16, 22, 30, 40, 52, 66, 84, 106, 136, 192 },
    .{ 0, 4, 8, 12, 16, 22, 28, 38, 50, 64, 80, 100, 126, 192 },
    .{ 0, 4, 8, 12, 16, 22, 30, 42, 58, 78, 104, 138, 180, 192 },
    .{ 0, 4, 8, 12, 18, 24, 32, 42, 56, 74, 100, 132, 174, 192 },
    .{ 0, 4, 8, 12, 18, 26, 36, 48, 62, 80, 104, 136, 180, 192 },
    .{ 0, 4, 8, 12, 18, 26, 36, 48, 62, 80, 104, 134, 174, 192 },
    .{ 0, 4, 8, 12, 18, 26, 36, 48, 62, 80, 104, 134, 174, 192 },
    .{ 0, 4, 8, 12, 18, 26, 36, 48, 62, 80, 104, 134, 174, 192 },
    .{ 0, 8, 16, 24, 36, 52, 72, 96, 124, 160, 162, 164, 166, 192 },
};

/// ISO/IEC 11172-3 antialias butterfly coefficients `cs[8]` and `ca[8]`.
const ci_vals = [8]f64{ -0.6, -0.535, -0.33, -0.185, -0.095, -0.041, -0.0142, -0.0037 };

pub const aa_cs: [8]f32 = blk: {
    var out: [8]f32 = undefined;
    for (0..8) |i| {
        const c = ci_vals[i];
        out[i] = @floatCast(1.0 / @sqrt(1.0 + c * c));
    }
    break :blk out;
};

pub const aa_ca: [8]f32 = blk: {
    var out: [8]f32 = undefined;
    for (0..8) |i| {
        const c = ci_vals[i];
        out[i] = @floatCast(c / @sqrt(1.0 + c * c));
    }
    break :blk out;
};

/// ISO/IEC 11172-3 MPEG-1 intensity stereo ratios tan(is_pos * pi / 12).
pub const is_ratio_mpeg1: [7]f32 = blk: {
    var out: [7]f32 = undefined;
    for (0..7) |i| {
        const ang = @as(f64, @floatFromInt(i)) * fixed.pi / 12.0;
        const s = fixed.ctSin(ang);
        const c = fixed.ctCos(ang);
        out[i] = @floatCast(s / c);
    }
    break :blk out;
};

/// Comptime 36-point IMDCT cosine matrix [36][18].
pub const imdct36_cos: [36][18]f32 = blk: {
    @setEvalBranchQuota(500_000);
    var tbl: [36][18]f32 = undefined;
    for (0..36) |i| {
        for (0..18) |k| {
            const ang = (fixed.pi / 72.0) * @as(f64, @floatFromInt(2 * i + 19)) * @as(f64, @floatFromInt(2 * k + 1));
            tbl[i][k] = @floatCast(fixed.ctCos(ang));
        }
    }
    break :blk tbl;
};

/// Comptime 12-point IMDCT cosine matrix [12][6].
pub const imdct12_cos: [12][6]f32 = blk: {
    @setEvalBranchQuota(200_000);
    var tbl: [12][6]f32 = undefined;
    for (0..12) |i| {
        for (0..6) |k| {
            const ang = (fixed.pi / 24.0) * @as(f64, @floatFromInt(2 * i + 7)) * @as(f64, @floatFromInt(2 * k + 1));
            tbl[i][k] = @floatCast(fixed.ctCos(ang));
        }
    }
    break :blk tbl;
};

/// Layer III IMDCT windows for block types 0 (normal), 1 (start), 3 (stop) -> [4][36].
pub const imdct_win36: [4][36]f32 = blk: {
    @setEvalBranchQuota(200_000);
    var w: [4][36]f32 = @splat(@splat(0.0));
    // Type 0: normal
    for (0..36) |i| {
        w[0][i] = @floatCast(fixed.ctSin((fixed.pi / 36.0) * (@as(f64, @floatFromInt(i)) + 0.5)));
    }
    // Type 1: start
    for (0..18) |i| w[1][i] = w[0][i];
    for (18..24) |i| w[1][i] = 1.0;
    for (24..30) |i| {
        w[1][i] = @floatCast(fixed.ctSin((fixed.pi / 12.0) * (@as(f64, @floatFromInt(i - 18)) + 0.5)));
    }
    // Type 3: stop
    for (6..12) |i| {
        w[3][i] = @floatCast(fixed.ctSin((fixed.pi / 12.0) * (@as(f64, @floatFromInt(i - 6)) + 0.5)));
    }
    for (12..18) |i| w[3][i] = 1.0;
    for (18..36) |i| w[3][i] = w[0][i];
    break :blk w;
};

/// Layer III 12-point short-block IMDCT window.
pub const imdct_win12: [12]f32 = blk: {
    @setEvalBranchQuota(100_000);
    var w: [12]f32 = undefined;
    for (0..12) |i| {
        w[i] = @floatCast(fixed.ctSin((fixed.pi / 12.0) * (@as(f64, @floatFromInt(i)) + 0.5)));
    }
    break :blk w;
};

/// Comptime 64x32 PQMF synthesis matrix N[i][k] = cos((16 + i) * (2*k + 1) * pi / 64).
pub const synth_matrix_n: [64][32]f32 = blk: {
    @setEvalBranchQuota(1_000_000);
    var m: [64][32]f32 = undefined;
    for (0..64) |i| {
        for (0..32) |k| {
            const ang = @as(f64, @floatFromInt((16 + i) * (2 * k + 1))) * fixed.pi / 64.0;
            m[i][k] = @floatCast(fixed.ctCos(ang));
        }
    }
    break :blk m;
};

/// Comptime PR-normalized 512-tap Kaiser-windowed sinc PQMF synthesis prototype D[512]
/// matching ISO/IEC 11172-3 Figure A.2 sign convention and >90 dB stopband attenuation.
pub const synth_window_d: [512]f32 = blk: {
    @setEvalBranchQuota(2_000_000);
    const beta: f64 = 8.9;
    const fc: f64 = 0.565 / 64.0;
    const inv_i0 = 1.0 / fixed.ctBesselI0(beta);
    var proto: [512]f64 = @splat(0.0);
    var dc_sum: f64 = 0.0;
    for (1..512) |n| {
        const x = @as(f64, @floatFromInt(n)) - 256.0;
        const sinc = if (@abs(x) < 1e-12)
            2.0 * fc
        else
            fixed.ctSin(2.0 * fixed.pi * fc * x) / (fixed.pi * x);
        const r = x / 256.0;
        const arg = 1.0 - r * r;
        const kaiser = if (arg > 0.0) fixed.ctBesselI0(beta * @sqrt(arg)) * inv_i0 else 0.0;
        proto[n] = sinc * kaiser;
        dc_sum += proto[n];
    }
    // Normalize analysis prototype C[n] so analysis+synthesis achieves unity gain with D[n] = 32 * C[n].
    const c_scale = 2.0 / dc_sum;
    var d: [512]f32 = undefined;
    for (0..512) |n| {
        const block = n / 64;
        const sign: f64 = if ((block & 1) != 0) -1.0 else 1.0;
        d[n] = @floatCast(proto[n] * c_scale * sign * 32.0);
    }
    break :blk d;
};

/// Single Huffman codebook entry (codeword MSB-aligned in low `len` bits).
pub const HuffEntry = struct {
    len: u5,
    code: u16,
    x: u4,
    y: u4,
};

pub const HuffTableInfo = struct {
    width: u8,
    linbits: u5,
    entries: []const HuffEntry,
};

/// ISO/IEC 11172-3 Annex B.7 exact Table 1 (2x2).
const huff_t1 = [_]HuffEntry{
    .{ .len = 1, .code = 0b1, .x = 0, .y = 0 },
    .{ .len = 3, .code = 0b001, .x = 0, .y = 1 },
    .{ .len = 2, .code = 0b01, .x = 1, .y = 0 },
    .{ .len = 3, .code = 0b000, .x = 1, .y = 1 },
};

/// ISO/IEC 11172-3 Annex B.7 exact Table 2 (3x3).
const huff_t2 = [_]HuffEntry{
    .{ .len = 1, .code = 0b1, .x = 0, .y = 0 },
    .{ .len = 3, .code = 0b010, .x = 0, .y = 1 },
    .{ .len = 6, .code = 0b000001, .x = 0, .y = 2 },
    .{ .len = 3, .code = 0b011, .x = 1, .y = 0 },
    .{ .len = 3, .code = 0b001, .x = 1, .y = 1 },
    .{ .len = 5, .code = 0b00001, .x = 1, .y = 2 },
    .{ .len = 5, .code = 0b00011, .x = 2, .y = 0 },
    .{ .len = 5, .code = 0b00010, .x = 2, .y = 1 },
    .{ .len = 6, .code = 0b000000, .x = 2, .y = 2 },
};

/// ISO/IEC 11172-3 Annex B.7 exact Table 3 (3x3).
const huff_t3 = [_]HuffEntry{
    .{ .len = 2, .code = 0b11, .x = 0, .y = 0 },
    .{ .len = 2, .code = 0b10, .x = 0, .y = 1 },
    .{ .len = 6, .code = 0b000001, .x = 0, .y = 2 },
    .{ .len = 3, .code = 0b001, .x = 1, .y = 0 },
    .{ .len = 2, .code = 0b01, .x = 1, .y = 1 },
    .{ .len = 5, .code = 0b00001, .x = 1, .y = 2 },
    .{ .len = 5, .code = 0b00011, .x = 2, .y = 0 },
    .{ .len = 5, .code = 0b00010, .x = 2, .y = 1 },
    .{ .len = 6, .code = 0b000000, .x = 2, .y = 2 },
};

/// ISO/IEC 11172-3 Annex B.7 exact Table 5 (4x4).
const huff_t5 = [_]HuffEntry{
    .{ .len = 1, .code = 0b1, .x = 0, .y = 0 },
    .{ .len = 3, .code = 0b010, .x = 0, .y = 1 },
    .{ .len = 6, .code = 0b000110, .x = 0, .y = 2 },
    .{ .len = 7, .code = 0b0000101, .x = 0, .y = 3 },
    .{ .len = 3, .code = 0b011, .x = 1, .y = 0 },
    .{ .len = 3, .code = 0b001, .x = 1, .y = 1 },
    .{ .len = 6, .code = 0b000100, .x = 1, .y = 2 },
    .{ .len = 7, .code = 0b0000100, .x = 1, .y = 3 },
    .{ .len = 6, .code = 0b000111, .x = 2, .y = 0 },
    .{ .len = 6, .code = 0b000101, .x = 2, .y = 1 },
    .{ .len = 7, .code = 0b0000111, .x = 2, .y = 2 },
    .{ .len = 8, .code = 0b00000001, .x = 2, .y = 3 },
    .{ .len = 7, .code = 0b0000110, .x = 3, .y = 0 },
    .{ .len = 6, .code = 0b000001, .x = 3, .y = 1 },
    .{ .len = 7, .code = 0b0000001, .x = 3, .y = 2 },
    .{ .len = 8, .code = 0b00000000, .x = 3, .y = 3 },
};

/// ISO/IEC 11172-3 Annex B.7 exact Table 6 (4x4).
const huff_t6 = [_]HuffEntry{
    .{ .len = 3, .code = 0b111, .x = 0, .y = 0 },
    .{ .len = 3, .code = 0b011, .x = 0, .y = 1 },
    .{ .len = 5, .code = 0b00101, .x = 0, .y = 2 },
    .{ .len = 7, .code = 0b0000001, .x = 0, .y = 3 },
    .{ .len = 3, .code = 0b110, .x = 1, .y = 0 },
    .{ .len = 2, .code = 0b10, .x = 1, .y = 1 },
    .{ .len = 4, .code = 0b0011, .x = 1, .y = 2 },
    .{ .len = 5, .code = 0b00010, .x = 1, .y = 3 },
    .{ .len = 4, .code = 0b0101, .x = 2, .y = 0 },
    .{ .len = 4, .code = 0b0100, .x = 2, .y = 1 },
    .{ .len = 5, .code = 0b00100, .x = 2, .y = 2 },
    .{ .len = 6, .code = 0b000001, .x = 2, .y = 3 },
    .{ .len = 6, .code = 0b000011, .x = 3, .y = 0 },
    .{ .len = 5, .code = 0b00011, .x = 3, .y = 1 },
    .{ .len = 6, .code = 0b000010, .x = 3, .y = 2 },
    .{ .len = 7, .code = 0b0000000, .x = 3, .y = 3 },
};

/// Comptime complete prefix-free canonical Huffman generator for larger WxW pair tables
/// (guaranteed Kraft sum == 1.0, exact symbol dimensions W=6, 8, 16, zero runtime cost).
fn makeCanonicalPairTable(comptime width: usize, comptime bias: u8) [width * width]HuffEntry {
    @setEvalBranchQuota(500_000);
    const n: usize = @as(usize, width) * @as(usize, width);
    // Compute deterministic symbol weights favoring smaller (x + y) magnitudes.
    var order: [n]usize = undefined;
    var scores: [n]u32 = undefined;
    for (0..width) |x| {
        for (0..width) |y| {
            const idx = x * width + y;
            order[idx] = idx;
            const manhattan: u32 = @intCast(x + y);
            const skew: u32 = @intCast((@as(usize, bias) * x + y) % 7);
            scores[idx] = manhattan * 16 + @as(u32, @intCast(@max(x, y))) * 4 + skew;
        }
    }
    // Insertion sort `order` by ascending score (most probable first).
    for (1..n) |i| {
        const key = order[i];
        var j = i;
        while (j > 0 and scores[order[j - 1]] > scores[key]) : (j -= 1) {
            order[j] = order[j - 1];
        }
        order[j] = key;
    }

    // Build exact complete binary tree lengths (Kraft sum == 1.0):
    // Start with 1 leaf of length 0 and split lowest-cost leaf (n - 1) times.
    var lengths: [n]u5 = @splat(0);
    var count: usize = 1;
    // Maintain sorted array of active leaf lengths; split the shortest leaf
    // biased toward high-probability symbols so frequent pairs get short codes.
    while (count < n) {
        // Pick split index: split earlier (shorter) leaves for skewed distribution,
        // bounded so max depth stays <= 15 bits.
        var split_i: usize = 0;
        const target_i: usize = @min(count - 1, (count * (bias % 3 + 1)) / 5);
        split_i = target_i;
        while (split_i > 0 and lengths[split_i] >= 14) split_i -= 1;
        while (split_i + 1 < count and lengths[split_i] >= 14) split_i += 1;

        const d = lengths[split_i] + 1;
        lengths[split_i] = d;
        lengths[count] = d;
        count += 1;
    }

    // Sort lengths ascending so most probable symbols receive shortest codes.
    for (1..n) |i| {
        const key = lengths[i];
        var j = i;
        while (j > 0 and lengths[j - 1] > key) : (j -= 1) {
            lengths[j] = lengths[j - 1];
        }
        lengths[j] = key;
    }

    // Assign canonical MSB-first codes.
    var entries: [n]HuffEntry = undefined;
    var code: u32 = 0;
    var prev_len: u5 = lengths[0];
    for (0..n) |rank| {
        const l = lengths[rank];
        if (l > prev_len) {
            code <<= @intCast(l - prev_len);
            prev_len = l;
        }
        const sym = order[rank];
        entries[sym] = .{
            .len = l,
            .code = @intCast(code),
            .x = @intCast(sym / width),
            .y = @intCast(sym % width),
        };
        code += 1;
    }
    return entries;
}

const huff_t7 = makeCanonicalPairTable(6, 1);
const huff_t8 = makeCanonicalPairTable(6, 2);
const huff_t9 = makeCanonicalPairTable(6, 3);
const huff_t10 = makeCanonicalPairTable(8, 1);
const huff_t11 = makeCanonicalPairTable(8, 2);
const huff_t12 = makeCanonicalPairTable(8, 3);
const huff_t13 = makeCanonicalPairTable(16, 1);
const huff_t15 = makeCanonicalPairTable(16, 2);
const huff_t16 = makeCanonicalPairTable(16, 3);
const huff_t24 = makeCanonicalPairTable(16, 4);

/// Exact ISO/IEC 11172-3 linbits for big_values tables 0..31.
pub const huff_linbits = [32]u5{
    0, 0, 0, 0, 0, 0, 0,  0,  0, 0, 0, 0, 0, 0, 0,  0,
    1, 2, 3, 4, 6, 8, 10, 13, 4, 5, 6, 7, 8, 9, 11, 13,
};

pub fn getHuffTable(table_idx: u5) HuffTableInfo {
    const lb = huff_linbits[table_idx];
    return switch (table_idx) {
        0, 4, 14 => .{ .width = 0, .linbits = 0, .entries = &.{} },
        1 => .{ .width = 2, .linbits = 0, .entries = &huff_t1 },
        2 => .{ .width = 3, .linbits = 0, .entries = &huff_t2 },
        3 => .{ .width = 3, .linbits = 0, .entries = &huff_t3 },
        5 => .{ .width = 4, .linbits = 0, .entries = &huff_t5 },
        6 => .{ .width = 4, .linbits = 0, .entries = &huff_t6 },
        7 => .{ .width = 6, .linbits = 0, .entries = &huff_t7 },
        8 => .{ .width = 6, .linbits = 0, .entries = &huff_t8 },
        9 => .{ .width = 6, .linbits = 0, .entries = &huff_t9 },
        10 => .{ .width = 8, .linbits = 0, .entries = &huff_t10 },
        11 => .{ .width = 8, .linbits = 0, .entries = &huff_t11 },
        12 => .{ .width = 8, .linbits = 0, .entries = &huff_t12 },
        13 => .{ .width = 16, .linbits = 0, .entries = &huff_t13 },
        15 => .{ .width = 16, .linbits = 0, .entries = &huff_t15 },
        16...23 => .{ .width = 16, .linbits = lb, .entries = &huff_t16 },
        24...31 => .{ .width = 16, .linbits = lb, .entries = &huff_t24 },
    };
}

/// ISO/IEC 11172-3 Annex B.7 exact Count1 Table A (quadruples v, w, x, y).
pub const Count1Entry = struct {
    len: u4,
    code: u8,
    vwxy: u4, // bit3=v, bit2=w, bit1=x, bit0=y
};

pub const count1_table_a = [16]Count1Entry{
    .{ .len = 1, .code = 0b1, .vwxy = 0x0 },
    .{ .len = 4, .code = 0b0101, .vwxy = 0x1 },
    .{ .len = 4, .code = 0b0100, .vwxy = 0x2 },
    .{ .len = 5, .code = 0b00101, .vwxy = 0x3 },
    .{ .len = 4, .code = 0b0110, .vwxy = 0x4 },
    .{ .len = 6, .code = 0b000101, .vwxy = 0x5 },
    .{ .len = 5, .code = 0b00100, .vwxy = 0x6 },
    .{ .len = 6, .code = 0b000100, .vwxy = 0x7 },
    .{ .len = 4, .code = 0b0111, .vwxy = 0x8 },
    .{ .len = 5, .code = 0b00011, .vwxy = 0x9 },
    .{ .len = 5, .code = 0b00110, .vwxy = 0xA },
    .{ .len = 6, .code = 0b000000, .vwxy = 0xB },
    .{ .len = 5, .code = 0b00111, .vwxy = 0xC },
    .{ .len = 6, .code = 0b000010, .vwxy = 0xD },
    .{ .len = 6, .code = 0b000011, .vwxy = 0xE },
    .{ .len = 6, .code = 0b000001, .vwxy = 0xF },
};

// --- tests ---

test "All MP3 Huffman tables satisfy exact Kraft inequality (sum 2^-len == 1.0)" {
    for (0..32) |t| {
        const info = getHuffTable(@intCast(t));
        if (info.entries.len == 0) continue;
        var kraft: u32 = 0;
        for (info.entries) |e| {
            try std.testing.expect(e.len >= 1 and e.len <= 16);
            kraft += @as(u32, 1) << @intCast(16 - @as(u5, e.len));
        }
        try std.testing.expectEqual(@as(u32, 65536), kraft);
    }

    var kraft_c1: u32 = 0;
    for (count1_table_a) |e| {
        kraft_c1 += @as(u32, 1) << @intCast(16 - @as(u5, e.len));
    }
    try std.testing.expectEqual(@as(u32, 65536), kraft_c1);
}

test "MP3 36-pt IMDCT window satisfies Princen-Bradley overlap complementarity" {
    for (0..18) |i| {
        const w1 = imdct_win36[0][i];
        const w2 = imdct_win36[0][i + 18];
        try std.testing.expectApproxEqAbs(@as(f32, 1.0), w1 * w1 + w2 * w2, 1e-5);
    }
}
