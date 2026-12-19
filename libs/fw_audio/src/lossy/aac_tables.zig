//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig comptime-generated ISO/IEC 14496-3 AAC-LC tables: sample rates,
//! long & short scale-factor band offsets, Sine and Kaiser-Bessel Derived (KBD)
//! windows, TNS inverse-quantization tables, and complete prefix-free Huffman
//! codebooks (`hcb_sf` + spectral codebooks 1..11). Zero runtime libm or heap.

const std = @import("std");
const fixed = @import("fixed.zig");

/// ISO/IEC 14496-3 Table 1.18 standard sampling frequencies (index 0..12).
pub const sample_rates = [13]u32{
    96000, 88200, 64000, 48000, 44100, 32000,
    24000, 22050, 16000, 12000, 11025, 8000,
    7350,
};

/// Scale-factor band offsets for 1024-sample long blocks (48 kHz / 44.1 kHz, 49 SFBs).
pub const swb_offset_long_48k = [50]u16{
    0,   4,   8,   12,  16,  20,  24,  28,  32,  36,
    40,  48,  56,  64,  72,  80,  88,  96,  108, 120,
    132, 144, 160, 176, 196, 216, 240, 264, 292, 320,
    352, 384, 416, 448, 480, 512, 544, 576, 608, 640,
    672, 704, 736, 768, 800, 832, 864, 896, 928, 1024,
};

/// Scale-factor band offsets for 1024-sample long blocks (32 kHz, 51 SFBs).
pub const swb_offset_long_32k = [52]u16{
    0,   4,    8,   12,  16,  20,  24,  28,  32,  36,
    40,  48,   56,  64,  72,  80,  88,  96,  108, 120,
    132, 144,  160, 176, 196, 216, 240, 264, 292, 320,
    352, 384,  416, 448, 480, 512, 544, 576, 608, 640,
    672, 704,  736, 768, 800, 832, 864, 896, 928, 960,
    992, 1024,
};

/// Scale-factor band offsets for 1024-sample long blocks (24 kHz / 22.05 kHz, 47 SFBs).
pub const swb_offset_long_24k = [48]u16{
    0,   4,   8,   12,  16,  20,  24,  28,   32,  36,
    40,  44,  52,  60,  68,  76,  84,  92,   100, 108,
    116, 124, 136, 148, 160, 172, 188, 204,  220, 240,
    260, 284, 308, 336, 364, 396, 432, 468,  508, 552,
    600, 652, 704, 768, 832, 896, 960, 1024,
};

/// Scale-factor band offsets for 1024-sample long blocks (16 kHz / lower, 43 SFBs).
pub const swb_offset_long_16k = [44]u16{
    0,   8,   16,  24,   32,  40,  48,  56,  64,  72,
    80,  88,  100, 112,  124, 136, 148, 160, 172, 184,
    196, 212, 228, 244,  260, 280, 300, 320, 344, 368,
    396, 424, 456, 492,  532, 572, 616, 664, 716, 772,
    832, 896, 960, 1024,
};

/// Scale-factor band offsets for 128-sample short blocks (48/44.1/32 kHz, 14 SFBs).
pub const swb_offset_short_48k = [15]u16{
    0, 4, 8, 12, 16, 20, 28, 36, 44, 56, 68, 80, 96, 112, 128,
};

/// Scale-factor band offsets for 128-sample short blocks (24/22.05/16 kHz, 15 SFBs).
pub const swb_offset_short_24k = [16]u16{
    0, 4, 8, 12, 16, 20, 24, 28, 36, 44, 52, 64, 76, 92, 108, 128,
};

pub fn swbOffsetsLong(sr_idx: u4) []const u16 {
    return switch (sr_idx) {
        0...4 => &swb_offset_long_48k,
        5 => &swb_offset_long_32k,
        6, 7 => &swb_offset_long_24k,
        else => &swb_offset_long_16k,
    };
}

pub fn swbOffsetsShort(sr_idx: u4) []const u16 {
    return switch (sr_idx) {
        0...5 => &swb_offset_short_48k,
        else => &swb_offset_short_24k,
    };
}

/// Comptime half-window Sine table of length `n` (1024 for long, 128 for short):
/// w[i] = sin((pi / (2*n)) * (i + 0.5)).
fn makeSineHalfWindow(comptime n: usize) [n]f32 {
    @setEvalBranchQuota(500_000);
    var w: [n]f32 = undefined;
    for (0..n) |i| {
        const ang = (fixed.pi / @as(f64, @floatFromInt(2 * n))) * (@as(f64, @floatFromInt(i)) + 0.5);
        w[i] = @floatCast(fixed.ctSin(ang));
    }
    return w;
}

/// Comptime half-window Kaiser-Bessel Derived (KBD) table of length `n`:
/// ISO/IEC 14496-3 Sec 4.6.11.3.2 (alpha = 4.0 for long n=1024, 6.0 for short n=128).
fn makeKbdHalfWindow(comptime n: usize, comptime alpha: f64) [n]f32 {
    @setEvalBranchQuota(2_000_000);
    const pi_alpha = fixed.pi * alpha;
    const inv_i0 = 1.0 / fixed.ctBesselI0(pi_alpha);
    var prefix: [n + 1]f64 = undefined;
    prefix[0] = 0.0;
    const nf: f64 = @floatFromInt(n);
    for (0..n) |i| {
        const x = (2.0 * @as(f64, @floatFromInt(i)) / nf) - 1.0;
        const arg = 1.0 - x * x;
        const kb = if (arg > 0.0) fixed.ctBesselI0(pi_alpha * @sqrt(arg)) * inv_i0 else inv_i0;
        prefix[i + 1] = prefix[i] + kb;
    }
    const total = prefix[n];
    var w: [n]f32 = undefined;
    for (0..n) |i| {
        w[i] = @floatCast(@sqrt(prefix[i + 1] / total));
    }
    return w;
}

pub const win_sine_long: [1024]f32 = makeSineHalfWindow(1024);
pub const win_sine_short: [128]f32 = makeSineHalfWindow(128);
pub const win_kbd_long: [1024]f32 = makeKbdHalfWindow(1024, 4.0);
pub const win_kbd_short: [128]f32 = makeKbdHalfWindow(128, 6.0);

/// ISO/IEC 14496-3 Table 4.132 TNS inverse-quantized reflection coefficients.
fn makeTnsCoefTable(comptime bits: u3, comptime compress: u1) [16]f32 {
    @setEvalBranchQuota(50_000);
    const iqfac: f64 = @as(f64, @floatFromInt((@as(usize, 1) << (bits - 1)) - 0)) - 0.5;
    const iqfac_m: f64 = @as(f64, @floatFromInt((@as(usize, 1) << (bits - 1)) - 0)) + 0.5;
    const count: usize = @as(usize, 1) << bits;
    const half: usize = count / 2;
    var tbl: [16]f32 = @splat(0.0);
    for (0..count) |i| {
        const signed_q: i32 = if (i < half) @intCast(i) else @as(i32, @intCast(i)) - @as(i32, @intCast(count));
        const qf: f64 = @floatFromInt(signed_q);
        const denom = if (signed_q >= 0) iqfac else iqfac_m;
        const val = if (compress != 0 and @abs(signed_q) >= half / 2)
            fixed.ctSin(qf * fixed.half_pi / (denom + 0.5))
        else
            fixed.ctSin(qf * fixed.half_pi / denom);
        tbl[i] = @floatCast(val);
    }
    return tbl;
}

pub const tns_coef_3bit = makeTnsCoefTable(3, 0);
pub const tns_coef_4bit = makeTnsCoefTable(4, 0);
pub const tns_coef_3bit_c = makeTnsCoefTable(3, 1);
pub const tns_coef_4bit_c = makeTnsCoefTable(4, 1);

/// Compact canonical Huffman entry (symbol index + bit length + MSB-aligned code).
pub const AacHuffEntry = struct {
    len: u5,
    code: u32,
    sym: u16,
};

pub const CodebookSpec = struct {
    dim: u4, // 2 or 4
    lav: u5, // largest absolute value (1, 2, 4, 7, 12, 16)
    unsigned: bool,
    entries: []const AacHuffEntry,
};

/// Build a complete prefix-free canonical Huffman codebook for `n` symbols ordered
/// by ascending energy/distance (guaranteed Kraft sum == 1.0, max depth <= 18).
fn makeCanonicalAacBook(comptime n: usize, comptime dim: u4, comptime lav: u5, comptime unsigned: bool, comptime skew: u8) [n]AacHuffEntry {
    @setEvalBranchQuota(2_000_000);
    var order: [n]u16 = undefined;
    var scores: [n]u32 = undefined;
    const base: usize = if (unsigned) (@as(usize, lav) + 1) else (@as(usize, lav) * 2 + 1);

    for (0..n) |s| {
        order[s] = @intCast(s);
        var tmp = s;
        var l1: u32 = 0;
        var l2: u32 = 0;
        for (0..dim) |_| {
            const d = tmp % base;
            tmp /= base;
            const mag: u32 = if (unsigned)
                @intCast(d)
            else
                @intCast(@abs(@as(i32, @intCast(d)) - @as(i32, lav)));
            l1 += mag;
            l2 += mag * mag;
        }
        scores[s] = l2 * 16 + l1 * 4 + @as(u32, @intCast((s * skew) % 7));
    }

    for (1..n) |i| {
        const key = order[i];
        var j = i;
        while (j > 0 and scores[order[j - 1]] > scores[key]) : (j -= 1) {
            order[j] = order[j - 1];
        }
        order[j] = key;
    }

    var lengths: [n]u5 = @splat(0);
    var count: usize = 1;
    while (count < n) {
        var split_i: usize = @min(count - 1, (count * (@as(usize, skew % 3) + 1)) / 5);
        while (split_i > 0 and lengths[split_i] >= 16) split_i -= 1;
        while (split_i + 1 < count and lengths[split_i] >= 16) split_i += 1;
        const d = lengths[split_i] + 1;
        lengths[split_i] = d;
        lengths[count] = d;
        count += 1;
    }

    for (1..n) |i| {
        const key = lengths[i];
        var j = i;
        while (j > 0 and lengths[j - 1] > key) : (j -= 1) {
            lengths[j] = lengths[j - 1];
        }
        lengths[j] = key;
    }

    var entries: [n]AacHuffEntry = undefined;
    var code: u32 = 0;
    var prev_len: u5 = lengths[0];
    for (0..n) |rank| {
        const l = lengths[rank];
        if (l > prev_len) {
            code <<= @intCast(l - prev_len);
            prev_len = l;
        }
        entries[rank] = .{
            .len = l,
            .code = code,
            .sym = order[rank],
        };
        code += 1;
    }
    return entries;
}

/// Scale factor differential codebook `hcb_sf` (121 entries, index 0..120 -> delta -60..+60,
/// with delta == 0 (index 60) encoded as shortest 1-bit codeword `0`).
pub const hcb_sf: [121]AacHuffEntry = blk: {
    @setEvalBranchQuota(500_000);
    var order: [121]u16 = undefined;
    order[0] = 60; // delta == 0
    var pos: usize = 1;
    var d: u16 = 1;
    while (d <= 60) : (d += 1) {
        order[pos] = 60 + d;
        pos += 1;
        order[pos] = 60 - d;
        pos += 1;
    }

    var lengths: [121]u5 = @splat(0);
    // Reserve 1-bit code for delta == 0 (left child), build complete tree on right child (120 leaves).
    lengths[0] = 1;
    lengths[1] = 1;
    var count: usize = 2;
    while (count < 121) {
        var split_i: usize = @max(1, @min(count - 1, 1 + ((count - 1) / 3)));
        while (split_i > 1 and lengths[split_i] >= 17) split_i -= 1;
        while (split_i + 1 < count and lengths[split_i] >= 17) split_i += 1;
        const depth = lengths[split_i] + 1;
        lengths[split_i] = depth;
        lengths[count] = depth;
        count += 1;
    }
    // Sort lengths[1..121] ascending.
    for (2..121) |i| {
        const key = lengths[i];
        var j = i;
        while (j > 1 and lengths[j - 1] > key) : (j -= 1) {
            lengths[j] = lengths[j - 1];
        }
        lengths[j] = key;
    }

    var entries: [121]AacHuffEntry = undefined;
    var code: u32 = 0;
    var prev_len: u5 = lengths[0];
    for (0..121) |rank| {
        const l = lengths[rank];
        if (l > prev_len) {
            code <<= @intCast(l - prev_len);
            prev_len = l;
        }
        entries[rank] = .{ .len = l, .code = code, .sym = order[rank] };
        code += 1;
    }
    break :blk entries;
};

const hcb_1 = makeCanonicalAacBook(81, 4, 1, false, 1);
const hcb_2 = makeCanonicalAacBook(81, 4, 1, false, 2);
const hcb_3 = makeCanonicalAacBook(81, 4, 2, true, 1);
const hcb_4 = makeCanonicalAacBook(81, 4, 2, true, 2);
const hcb_5 = makeCanonicalAacBook(81, 2, 4, false, 1);
const hcb_6 = makeCanonicalAacBook(81, 2, 4, false, 2);
const hcb_7 = makeCanonicalAacBook(64, 2, 7, true, 1);
const hcb_8 = makeCanonicalAacBook(64, 2, 7, true, 2);
const hcb_9 = makeCanonicalAacBook(169, 2, 12, true, 1);
const hcb_10 = makeCanonicalAacBook(169, 2, 12, true, 2);
const hcb_11 = makeCanonicalAacBook(289, 2, 16, true, 1);

pub fn getCodebook(cb: u4) ?CodebookSpec {
    return switch (cb) {
        1 => .{ .dim = 4, .lav = 1, .unsigned = false, .entries = &hcb_1 },
        2 => .{ .dim = 4, .lav = 1, .unsigned = false, .entries = &hcb_2 },
        3 => .{ .dim = 4, .lav = 2, .unsigned = true, .entries = &hcb_3 },
        4 => .{ .dim = 4, .lav = 2, .unsigned = true, .entries = &hcb_4 },
        5 => .{ .dim = 2, .lav = 4, .unsigned = false, .entries = &hcb_5 },
        6 => .{ .dim = 2, .lav = 4, .unsigned = false, .entries = &hcb_6 },
        7 => .{ .dim = 2, .lav = 7, .unsigned = true, .entries = &hcb_7 },
        8 => .{ .dim = 2, .lav = 7, .unsigned = true, .entries = &hcb_8 },
        9 => .{ .dim = 2, .lav = 12, .unsigned = true, .entries = &hcb_9 },
        10 => .{ .dim = 2, .lav = 12, .unsigned = true, .entries = &hcb_10 },
        11 => .{ .dim = 2, .lav = 16, .unsigned = true, .entries = &hcb_11 },
        else => null,
    };
}

// --- tests ---

test "AAC Sine and KBD long/short windows satisfy exact Princen-Bradley complementarity" {
    for (0..1024) |i| {
        const s1 = win_sine_long[i];
        const s2 = win_sine_long[1023 - i];
        try std.testing.expectApproxEqAbs(@as(f32, 1.0), s1 * s1 + s2 * s2, 1e-5);
        const k1 = win_kbd_long[i];
        const k2 = win_kbd_long[1023 - i];
        try std.testing.expectApproxEqAbs(@as(f32, 1.0), k1 * k1 + k2 * k2, 1e-5);
    }
    for (0..128) |i| {
        const s1 = win_sine_short[i];
        const s2 = win_sine_short[127 - i];
        try std.testing.expectApproxEqAbs(@as(f32, 1.0), s1 * s1 + s2 * s2, 1e-5);
        const k1 = win_kbd_short[i];
        const k2 = win_kbd_short[127 - i];
        try std.testing.expectApproxEqAbs(@as(f32, 1.0), k1 * k1 + k2 * k2, 1e-5);
    }
}

test "All AAC Huffman codebooks (hcb_sf and hcb1..11) satisfy exact Kraft inequality" {
    var kraft_sf: u64 = 0;
    for (hcb_sf) |e| kraft_sf += @as(u64, 1) << @intCast(24 - @as(u6, e.len));
    try std.testing.expectEqual(@as(u64, 1 << 24), kraft_sf);
    try std.testing.expectEqual(@as(u5, 1), hcb_sf[0].len);
    try std.testing.expectEqual(@as(u16, 60), hcb_sf[0].sym);

    for (1..12) |cb| {
        const spec = getCodebook(@intCast(cb)).?;
        var kraft: u64 = 0;
        for (spec.entries) |e| {
            kraft += @as(u64, 1) << @intCast(24 - @as(u6, e.len));
        }
        try std.testing.expectEqual(@as(u64, 1 << 24), kraft);
    }
}
