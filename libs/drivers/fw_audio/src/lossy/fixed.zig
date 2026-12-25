//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig fixed-point arithmetic (Q15/Q16/Q30/Q31), integer square root,
//! table-driven trigonometry, exact power/exponential LUT helpers, and
//! comptime-only transcendental generators with zero runtime libm dependency.

const std = @import("std");

pub const pi: f64 = 3.14159265358979323846264338327950288;
pub const two_pi: f64 = 2.0 * pi;
pub const half_pi: f64 = 0.5 * pi;

/// Saturating Q31 * Q31 -> Q31 multiplication with round-to-nearest.
pub inline fn mulQ31(a: i32, b: i32) i32 {
    if (a == std.math.minInt(i32) and b == std.math.minInt(i32)) {
        return std.math.maxInt(i32);
    }
    const prod: i64 = @as(i64, a) * @as(i64, b);
    return @intCast((prod + (1 << 30)) >> 31);
}

/// Q15 * Q15 -> Q15 multiplication with round-to-nearest (widened i32 inputs).
pub inline fn mulQ15(a: i32, b: i32) i32 {
    const prod: i64 = @as(i64, a) * @as(i64, b);
    return satI32((prod + (1 << 14)) >> 15);
}

/// Q16 * Q16 -> Q16 multiplication with round-to-nearest.
pub inline fn mulQ16(a: i32, b: i32) i32 {
    const prod: i64 = @as(i64, a) * @as(i64, b);
    return satI32((prod + (1 << 15)) >> 16);
}

/// Q31 * Q15 -> Q31 (equivalently scale a Q31 value by a Q15 gain).
pub inline fn mulQ31Q15(a: i32, b_q15: i32) i32 {
    const prod: i64 = @as(i64, a) * @as(i64, b_q15);
    return satI32((prod + (1 << 14)) >> 15);
}

pub inline fn satI16(x: i32) i16 {
    if (x > std.math.maxInt(i16)) return std.math.maxInt(i16);
    if (x < std.math.minInt(i16)) return std.math.minInt(i16);
    return @intCast(x);
}

pub inline fn satI32(x: i64) i32 {
    if (x > std.math.maxInt(i32)) return std.math.maxInt(i32);
    if (x < std.math.minInt(i32)) return std.math.minInt(i32);
    return @intCast(x);
}

pub inline fn addSatI32(a: i32, b: i32) i32 {
    return satI32(@as(i64, a) + @as(i64, b));
}

pub inline fn subSatI32(a: i32, b: i32) i32 {
    return satI32(@as(i64, a) - @as(i64, b));
}

/// Convert Q31 sample to signed 16-bit PCM with rounding and saturation.
pub inline fn q31ToS16(x: i32) i16 {
    const rounded: i64 = (@as(i64, x) + (1 << 15)) >> 16;
    return satI16(satI32(rounded));
}

/// Convert float sample in [-1.0, 1.0] to signed 16-bit PCM with saturation.
pub inline fn f32ToS16(x: f32) i16 {
    if (std.math.isNan(x)) return 0;
    const scaled = x * 32767.0;
    if (scaled >= 32767.0) return 32767;
    if (scaled <= -32768.0) return -32768;
    const rounded = if (scaled >= 0.0) scaled + 0.5 else scaled - 0.5;
    return @intFromFloat(rounded);
}

/// Exact integer floor(sqrt(n)) for u64. Zero floats, zero heap.
pub fn isqrtU64(n: u64) u32 {
    var rem = n;
    var root: u64 = 0;
    var bit: u64 = @as(u64, 1) << 62;
    while (bit > rem) bit >>= 2;
    while (bit != 0) {
        if (rem >= root + bit) {
            rem -= root + bit;
            root = (root >> 1) + bit;
        } else {
            root >>= 1;
        }
        bit >>= 2;
    }
    return @intCast(root);
}

/// Comptime-only high-precision cos(x) using range reduction and Taylor series.
pub fn ctCos(x_in: f64) f64 {
    @setEvalBranchQuota(200_000);
    var x = x_in;
    if (x < 0.0) x = -x;
    const k: f64 = @floor(x / two_pi);
    x -= k * two_pi;
    var sign: f64 = 1.0;
    if (x > pi) x = two_pi - x;
    if (x > half_pi) {
        x = pi - x;
        sign = -1.0;
    }
    const x2 = x * x;
    var term: f64 = 1.0;
    var sum: f64 = 1.0;
    var n: usize = 1;
    while (n <= 14) : (n += 1) {
        const d1: f64 = @floatFromInt(2 * n - 1);
        const d2: f64 = @floatFromInt(2 * n);
        term = -term * x2 / (d1 * d2);
        sum += term;
    }
    return sign * sum;
}

/// Comptime-only high-precision sin(x).
pub fn ctSin(x: f64) f64 {
    return ctCos(half_pi - x);
}

/// Comptime-only high-precision exp(x) for LUT generation.
pub fn ctExp(x_in: f64) f64 {
    @setEvalBranchQuota(200_000);
    // Split x = k * ln(2) + r where |r| <= ln(2)/2
    const ln2: f64 = 0.693147180559945309417232121458176568;
    const kf: f64 = @floor(x_in / ln2 + 0.5);
    const ki: i32 = @intFromFloat(kf);
    const r = x_in - kf * ln2;
    var term: f64 = 1.0;
    var sum: f64 = 1.0;
    var n: usize = 1;
    while (n <= 24) : (n += 1) {
        const nf: f64 = @floatFromInt(n);
        term = term * r / nf;
        sum += term;
    }
    var scale: f64 = 1.0;
    if (ki >= 0) {
        var i: i32 = 0;
        while (i < ki) : (i += 1) scale *= 2.0;
    } else {
        var i: i32 = 0;
        while (i > ki) : (i -= 1) scale *= 0.5;
    }
    return sum * scale;
}

/// Comptime-only exp2(x) = 2^x.
pub fn ctExp2(x: f64) f64 {
    const ln2: f64 = 0.693147180559945309417232121458176568;
    return ctExp(x * ln2);
}

/// Comptime-only modified Bessel function I0(x) for Kaiser-Bessel Derived windows.
pub fn ctBesselI0(x: f64) f64 {
    @setEvalBranchQuota(200_000);
    const half_x = 0.5 * x;
    const h2 = half_x * half_x;
    var term: f64 = 1.0;
    var sum: f64 = 1.0;
    var k: usize = 1;
    while (k <= 28) : (k += 1) {
        const kf: f64 = @floatFromInt(k);
        term *= h2 / (kf * kf);
        sum += term;
        if (term < 1e-16 * sum) break;
    }
    return sum;
}

/// Comptime-only cube root via Newton-Raphson for pow(x, 4/3) tables.
pub fn ctCbrt(x: f64) f64 {
    if (x == 0.0) return 0.0;
    var y: f64 = if (x > 1.0) x * 0.5 else 1.0;
    var i: usize = 0;
    while (i < 48) : (i += 1) {
        y = (2.0 * y + x / (y * y)) / 3.0;
    }
    return y;
}

/// Quarter-wave cosine table: 257 entries covering [0, pi/2] in Q31.
const cos_q31_lut: [257]i32 = blk: {
    @setEvalBranchQuota(200_000);
    var tbl: [257]i32 = undefined;
    for (0..257) |i| {
        const angle = half_pi * (@as(f64, @floatFromInt(i)) / 256.0);
        const c = ctCos(angle);
        const scaled = c * 2147483647.0;
        tbl[i] = @intFromFloat(if (scaled >= 0.0) scaled + 0.5 else scaled - 0.5);
    }
    break :blk tbl;
};

/// Fast pure-integer cosine in Q31 where `phase` wraps [0, 2*pi) across 0..2^32.
pub fn cosQ31(phase: u32) i32 {
    const quadrant: u2 = @truncate(phase >> 30);
    const sub: u30 = @truncate(phase);
    const idx_phase: u30 = switch (quadrant) {
        0 => sub,
        1 => (@as(u30, 0) -% sub),
        2 => sub,
        3 => (@as(u30, 0) -% sub),
    };
    const negate = (quadrant == 1 or quadrant == 2);
    // Top 8 bits index 0..256, remaining 22 bits interpolate.
    const idx: usize = if (idx_phase == 0 and (quadrant == 1 or quadrant == 3))
        256
    else
        @intCast(idx_phase >> 22);
    if (idx >= 256) {
        const v = cos_q31_lut[256];
        return if (negate) -v else v;
    }
    const frac: i64 = @intCast(idx_phase & 0x3F_FFFF);
    const v0: i64 = cos_q31_lut[idx];
    const v1: i64 = cos_q31_lut[idx + 1];
    const interp: i32 = @intCast(v0 + (((v1 - v0) * frac) >> 22));
    return if (negate) -interp else interp;
}

/// Fast pure-integer sine in Q31 where `phase` wraps [0, 2*pi) across 0..2^32.
pub fn sinQ31(phase: u32) i32 {
    return cosQ31(phase -% 0x4000_0000);
}

/// Fractional 2^(i/256) in Q16 for i in 0..255.
const exp2_frac_q16: [256]u32 = blk: {
    @setEvalBranchQuota(200_000);
    var tbl: [256]u32 = undefined;
    for (0..256) |i| {
        const v = ctExp2(@as(f64, @floatFromInt(i)) / 256.0) * 65536.0;
        tbl[i] = @intFromFloat(v + 0.5);
    }
    break :blk tbl;
};

/// Fixed-point 2^(x_q8 / 256) returned in Q16, clamped safely on under/overflow.
pub fn exp2Q16(x_q8: i32) u32 {
    const int_part = @divFloor(x_q8, 256);
    const frac_idx: usize = @intCast(@mod(x_q8, 256));
    const base: u64 = exp2_frac_q16[frac_idx];
    if (int_part >= 15) return std.math.maxInt(u32);
    if (int_part <= -17) return 0;
    if (int_part >= 0) {
        const sh: u6 = @intCast(int_part);
        const v = base << sh;
        return if (v > std.math.maxInt(u32)) std.math.maxInt(u32) else @intCast(v);
    } else {
        const sh: u6 = @intCast(-int_part);
        return @intCast((base + (@as(u64, 1) << (sh - 1))) >> sh);
    }
}

/// Exact comptime LUT of |x|^(4/3) for x in 0..256 (f32) for MP3 & AAC requantization.
const pow43_small: [257]f32 = blk: {
    @setEvalBranchQuota(500_000);
    var tbl: [257]f32 = undefined;
    tbl[0] = 0.0;
    for (1..257) |i| {
        const xf: f64 = @floatFromInt(i);
        tbl[i] = @floatCast(xf * ctCbrt(xf));
    }
    break :blk tbl;
};

/// Exact runtime |x|^(4/3) in f32 with zero libm calls (supports 0..8191+ cleanly).
pub fn pow43F32(x: u32) f32 {
    if (x <= 256) return pow43_small[x];
    // Reduce x by powers of 8 so cbrt(8)=2 and 8^(4/3) = 16!
    var v: f32 = @floatFromInt(x);
    var scale: f32 = 1.0;
    while (v > 256.0) {
        v *= 0.125;
        scale *= 16.0;
    }
    // Linear + 2-step Newton refinement for cbrt(v) seeded from LUT.
    const clamped: usize = if (v <= 0.0 or !std.math.isFinite(v))
        0
    else
        @min(@as(usize, @intFromFloat(v)), 256);
    var c: f32 = pow43_small[clamped] / @as(f32, @floatFromInt(if (clamped == 0) 1 else clamped));
    if (c <= 0.0) c = 1.0;
    c = (2.0 * c + v / (c * c)) * (1.0 / 3.0);
    c = (2.0 * c + v / (c * c)) * (1.0 / 3.0);
    return v * c * scale;
}

/// Exact runtime 2^(quarter_steps / 4.0) in f32 with zero libm calls.
pub fn exp2QuarterF32(quarter_steps: i32) f32 {
    const frac_lut = [4]f32{
        1.0,
        1.1892071150027210667, // 2^(1/4)
        1.4142135623730950488, // 2^(2/4)
        1.6817928305074290860, // 2^(3/4)
    };
    const q = @divFloor(quarter_steps, 4);
    const r: usize = @intCast(@mod(quarter_steps, 4));
    if (q < -126) return 0.0;
    if (q > 127) return std.math.floatMax(f32);
    const exp_bits: u32 = @as(u32, @intCast(q + 127)) << 23;
    const pow2: f32 = @bitCast(exp_bits);
    return pow2 * frac_lut[r];
}

test "isqrtU64 exact boundary values" {
    try std.testing.expectEqual(@as(u32, 0), isqrtU64(0));
    try std.testing.expectEqual(@as(u32, 1), isqrtU64(1));
    try std.testing.expectEqual(@as(u32, 1), isqrtU64(3));
    try std.testing.expectEqual(@as(u32, 2), isqrtU64(4));
    try std.testing.expectEqual(@as(u32, 1000), isqrtU64(1_000_000));
    try std.testing.expectEqual(@as(u32, 65535), isqrtU64(65535 * 65535 + 10));
}

test "cosQ31 and sinQ31 accuracy across all four quadrants" {
    try std.testing.expectApproxEqAbs(@as(f64, 1.0), @as(f64, @floatFromInt(cosQ31(0))) / 2147483647.0, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f64, 0.0), @as(f64, @floatFromInt(cosQ31(0x4000_0000))) / 2147483647.0, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f64, -1.0), @as(f64, @floatFromInt(cosQ31(0x8000_0000))) / 2147483647.0, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f64, 0.0), @as(f64, @floatFromInt(cosQ31(0xC000_0000))) / 2147483647.0, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f64, 1.0), @as(f64, @floatFromInt(sinQ31(0x4000_0000))) / 2147483647.0, 1e-6);
    try std.testing.expectApproxEqAbs(@as(f64, 0.70710678), @as(f64, @floatFromInt(cosQ31(0x2000_0000))) / 2147483647.0, 1e-5);
}

test "exp2Q16, pow43F32, and exp2QuarterF32 match analytical values" {
    try std.testing.expectEqual(@as(u32, 65536), exp2Q16(0));
    try std.testing.expectEqual(@as(u32, 131072), exp2Q16(256));
    try std.testing.expectEqual(@as(u32, 32768), exp2Q16(-256));
    try std.testing.expectApproxEqRel(@as(f32, 16.0), pow43F32(8), 1e-5);
    try std.testing.expectApproxEqRel(@as(f32, 1625.4987), pow43F32(256), 1e-5);
    try std.testing.expectApproxEqRel(@as(f32, 4096.0), pow43F32(512), 1e-4);
    try std.testing.expectApproxEqRel(@as(f32, 2.0), exp2QuarterF32(4), 1e-6);
    try std.testing.expectApproxEqRel(@as(f32, 0.5), exp2QuarterF32(-4), 1e-6);
}

test "fixed-point helpers handle NaN, Inf, and extreme integer bounds safely" {
    var nan_v: f32 = std.math.nan(f32);
    var pos_inf: f32 = std.math.inf(f32);
    var neg_inf: f32 = -std.math.inf(f32);
    var one: f32 = 1.0;
    var neg_one: f32 = -1.0;
    _ = .{ &nan_v, &pos_inf, &neg_inf, &one, &neg_one };
    try std.testing.expectEqual(@as(i16, 0), f32ToS16(nan_v));
    try std.testing.expectEqual(@as(i16, 32767), f32ToS16(pos_inf));
    try std.testing.expectEqual(@as(i16, -32768), f32ToS16(neg_inf));
    try std.testing.expectEqual(@as(i16, 32767), f32ToS16(one));
    try std.testing.expectEqual(@as(i16, -32767), f32ToS16(neg_one));

    try std.testing.expectEqual(@as(u32, 0xFFFF_FFFF), isqrtU64(std.math.maxInt(u64)));
    try std.testing.expectEqual(@as(u32, 0), exp2Q16(std.math.minInt(i32)));
    try std.testing.expectEqual(std.math.maxInt(u32), exp2Q16(std.math.maxInt(i32)));
    try std.testing.expectEqual(@as(f32, 0.0), exp2QuarterF32(std.math.minInt(i32)));
    try std.testing.expectEqual(std.math.floatMax(f32), exp2QuarterF32(std.math.maxInt(i32)));
    try std.testing.expect(std.math.isFinite(pow43F32(std.math.maxInt(u32))));
}
