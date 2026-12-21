//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1688: Cortex-M85 Helium MVE / `@Vector` vectorized EQ, gain, mix, and
//! FIR MAC kernels with bit-exact scalar parity and noise-floor verification.
//!
//! Every vectorized kernel uses 128-bit lane widths matching ARMv8.1-M Helium
//! MVE Q-registers (`@Vector(4, i32)`, `@Vector(4, f32)`, `@Vector(2, f64)`,
//! `@Vector(4, i64)` widened multiply-accumulate) while preserving identical
//! per-lane rounding and saturation semantics to the scalar reference kernels.
//!
//! Pure freestanding Zig, zero heap allocation.

const std = @import("std");
const builtin = @import("builtin");
const math = std.math;
const biquad = @import("biquad.zig");

/// Compile-time indication of whether the current target is Cortex-M85 / Thumb
/// with ARMv8.1-M Helium MVE enabled.
pub const target_has_mve: bool = blk: {
    if (builtin.cpu.arch != .thumb) break :blk false;
    break :blk std.Target.arm.featureSetHas(builtin.cpu.features, .mve);
};

pub const target_has_mve_fp: bool = blk: {
    if (builtin.cpu.arch != .thumb) break :blk false;
    break :blk std.Target.arm.featureSetHas(builtin.cpu.features, .mve_fp);
};

const Vec4i32 = @Vector(4, i32);
const Vec4i64 = @Vector(4, i64);
const Vec4f32 = @Vector(4, f32);
const Vec2f64 = @Vector(2, f64);

inline fn q31MulRoundSatScalar(sample: i32, gain_q31: i32) i32 {
    const prod: i64 = @as(i64, sample) * @as(i64, gain_q31);
    const rounded: i64 = prod +| (@as(i64, 1) << 30);
    const shifted: i64 = rounded >> 31;
    if (shifted > math.maxInt(i32)) return math.maxInt(i32);
    if (shifted < math.minInt(i32)) return math.minInt(i32);
    return @intCast(shifted);
}

inline fn satI64ToI32Vec4(v: Vec4i64) Vec4i32 {
    const max_v: Vec4i64 = @splat(math.maxInt(i32));
    const min_v: Vec4i64 = @splat(math.minInt(i32));
    const clamped = @max(min_v, @min(max_v, v));
    return @intCast(clamped);
}

/// Scalar Q31 gain kernel: `dst[i] = sat_q31(round(src[i] * gain_q31 / 2^31))`.
pub fn applyGainQ31Scalar(dst: []i32, src: []const i32, gain_q31: i32) void {
    const n = @min(dst.len, src.len);
    for (0..n) |i| {
        dst[i] = q31MulRoundSatScalar(src[i], gain_q31);
    }
}

/// Helium MVE / `@Vector(4, i32)` Q31 gain kernel. Bit-exact with scalar.
pub fn applyGainQ31Vec(dst: []i32, src: []const i32, gain_q31: i32) void {
    const n = @min(dst.len, src.len);
    const gain_v: Vec4i64 = @splat(@as(i64, gain_q31));
    const half_v: Vec4i64 = @splat(@as(i64, 1) << 30);
    const shift_v: @Vector(4, u6) = @splat(31);
    var i: usize = 0;
    while (i + 4 <= n) : (i += 4) {
        const s_v: Vec4i32 = src[i..][0..4].*;
        const s64: Vec4i64 = s_v;
        const prod = s64 * gain_v;
        const shifted = (prod +| half_v) >> shift_v;
        dst[i..][0..4].* = satI64ToI32Vec4(shifted);
    }
    while (i < n) : (i += 1) {
        dst[i] = q31MulRoundSatScalar(src[i], gain_q31);
    }
}

/// Scalar `f32` gain kernel.
pub fn applyGainF32Scalar(dst: []f32, src: []const f32, gain: f32) void {
    const n = @min(dst.len, src.len);
    for (0..n) |i| {
        dst[i] = src[i] * gain;
    }
}

/// Helium MVE / `@Vector(4, f32)` gain kernel. Bit-exact with scalar.
pub fn applyGainF32Vec(dst: []f32, src: []const f32, gain: f32) void {
    const n = @min(dst.len, src.len);
    const g_v: Vec4f32 = @splat(gain);
    var i: usize = 0;
    while (i + 4 <= n) : (i += 4) {
        const s_v: Vec4f32 = src[i..][0..4].*;
        dst[i..][0..4].* = s_v * g_v;
    }
    while (i < n) : (i += 1) {
        dst[i] = src[i] * gain;
    }
}

/// Scalar Q31 two-stream weighted mix: `dst[i] = sat_q31(a[i]*ga + b[i]*gb)`.
pub fn mixAddQ31Scalar(
    dst: []i32,
    a: []const i32,
    b: []const i32,
    gain_a_q31: i32,
    gain_b_q31: i32,
) void {
    const n = @min(dst.len, @min(a.len, b.len));
    const half: i64 = @as(i64, 1) << 30;
    for (0..n) |i| {
        const acc = (@as(i64, a[i]) * @as(i64, gain_a_q31)) +|
            (@as(i64, b[i]) * @as(i64, gain_b_q31));
        const shifted = (acc +| half) >> 31;
        dst[i] = if (shifted > math.maxInt(i32))
            math.maxInt(i32)
        else if (shifted < math.minInt(i32))
            math.minInt(i32)
        else
            @intCast(shifted);
    }
}

/// Helium MVE / `@Vector(4, i32)` Q31 two-stream mix. Bit-exact with scalar.
pub fn mixAddQ31Vec(
    dst: []i32,
    a: []const i32,
    b: []const i32,
    gain_a_q31: i32,
    gain_b_q31: i32,
) void {
    const n = @min(dst.len, @min(a.len, b.len));
    const ga_v: Vec4i64 = @splat(@as(i64, gain_a_q31));
    const gb_v: Vec4i64 = @splat(@as(i64, gain_b_q31));
    const half_v: Vec4i64 = @splat(@as(i64, 1) << 30);
    const shift_v: @Vector(4, u6) = @splat(31);
    var i: usize = 0;
    while (i + 4 <= n) : (i += 4) {
        const a_v: Vec4i64 = @as(Vec4i32, a[i..][0..4].*);
        const b_v: Vec4i64 = @as(Vec4i32, b[i..][0..4].*);
        const acc = (a_v * ga_v) +| (b_v * gb_v);
        dst[i..][0..4].* = satI64ToI32Vec4((acc +| half_v) >> shift_v);
    }
    while (i < n) : (i += 1) {
        const acc = (@as(i64, a[i]) * @as(i64, gain_a_q31)) +|
            (@as(i64, b[i]) * @as(i64, gain_b_q31));
        const shifted = (acc +| (@as(i64, 1) << 30)) >> 31;
        dst[i] = if (shifted > math.maxInt(i32))
            math.maxInt(i32)
        else if (shifted < math.minInt(i32))
            math.minInt(i32)
        else
            @intCast(shifted);
    }
}

/// Scalar `f32` two-stream weighted mix.
pub fn mixAddF32Scalar(
    dst: []f32,
    a: []const f32,
    b: []const f32,
    gain_a: f32,
    gain_b: f32,
) void {
    const n = @min(dst.len, @min(a.len, b.len));
    for (0..n) |i| {
        const pa = a[i] * gain_a;
        const pb = b[i] * gain_b;
        dst[i] = pa + pb;
    }
}

/// Helium MVE / `@Vector(4, f32)` two-stream weighted mix. Bit-exact with scalar.
pub fn mixAddF32Vec(
    dst: []f32,
    a: []const f32,
    b: []const f32,
    gain_a: f32,
    gain_b: f32,
) void {
    const n = @min(dst.len, @min(a.len, b.len));
    const ga_v: Vec4f32 = @splat(gain_a);
    const gb_v: Vec4f32 = @splat(gain_b);
    var i: usize = 0;
    while (i + 4 <= n) : (i += 4) {
        const a_v: Vec4f32 = a[i..][0..4].*;
        const b_v: Vec4f32 = b[i..][0..4].*;
        const pa = a_v * ga_v;
        const pb = b_v * gb_v;
        dst[i..][0..4].* = pa + pb;
    }
    while (i < n) : (i += 1) {
        const pa = a[i] * gain_a;
        const pb = b[i] * gain_b;
        dst[i] = pa + pb;
    }
}

/// 4-channel parallel Q31 biquad state packed into Helium MVE 4-lane vectors.
/// Bit-exact with four independent scalar `biquad.BiquadQ31` instances.
pub const Biquad4ChQ31Vec = struct {
    coeffs: biquad.CoeffsQ31 = biquad.CoeffsQ31.bypass(),
    z1: Vec4i64 = @splat(0),
    z2: Vec4i64 = @splat(0),

    pub fn init(coeffs: biquad.CoeffsQ31) Biquad4ChQ31Vec {
        return .{ .coeffs = coeffs, .z1 = @splat(0), .z2 = @splat(0) };
    }

    pub fn reset(self: *Biquad4ChQ31Vec) void {
        self.z1 = @splat(0);
        self.z2 = @splat(0);
    }

    pub fn processBlock(self: *Biquad4ChQ31Vec, frames: [][4]i32) void {
        const b0: Vec4i64 = @splat(@as(i64, self.coeffs.b0));
        const b1: Vec4i64 = @splat(@as(i64, self.coeffs.b1));
        const b2: Vec4i64 = @splat(@as(i64, self.coeffs.b2));
        const a1: Vec4i64 = @splat(@as(i64, self.coeffs.a1));
        const a2: Vec4i64 = @splat(@as(i64, self.coeffs.a2));
        const fb: u6 = @as(u6, self.coeffs.frac_bits);
        const half: Vec4i64 = @splat(if (fb == 0) @as(i64, 0) else @as(i64, 1) << (fb - 1));
        const shift: @Vector(4, u6) = @splat(fb);

        var z1 = self.z1;
        var z2 = self.z2;
        for (frames) |*frame| {
            const x_v: Vec4i64 = @as(Vec4i32, frame.*);
            const acc = b0 * x_v +| z1;
            const y_i32 = satI64ToI32Vec4((acc +| half) >> shift);
            const y_v: Vec4i64 = y_i32;
            z1 = (b1 * x_v -| a1 * y_v) +| z2;
            z2 = b2 * x_v -| a2 * y_v;
            frame.* = y_i32;
        }
        self.z1 = z1;
        self.z2 = z2;
    }
};

/// Scalar reference for 4-channel Q31 biquad block processing.
pub fn biquad4ChQ31Scalar(filters: *[4]biquad.BiquadQ31, frames: [][4]i32) void {
    for (frames) |*frame| {
        for (0..4) |ch| {
            frame[ch] = filters[ch].processSample(frame[ch]);
        }
    }
}

/// 4-channel parallel `f32` biquad state in `@Vector(4, f32)` (Helium MVE float).
pub const Biquad4ChF32Vec = struct {
    b0: f32 = 1.0,
    b1: f32 = 0.0,
    b2: f32 = 0.0,
    a1: f32 = 0.0,
    a2: f32 = 0.0,
    z1: Vec4f32 = @splat(0.0),
    z2: Vec4f32 = @splat(0.0),

    pub fn init(coeffs: biquad.CoeffsF64) Biquad4ChF32Vec {
        return .{
            .b0 = @floatCast(coeffs.b0),
            .b1 = @floatCast(coeffs.b1),
            .b2 = @floatCast(coeffs.b2),
            .a1 = @floatCast(coeffs.a1),
            .a2 = @floatCast(coeffs.a2),
        };
    }

    pub fn processBlock(self: *Biquad4ChF32Vec, frames: [][4]f32) void {
        const b0: Vec4f32 = @splat(self.b0);
        const b1: Vec4f32 = @splat(self.b1);
        const b2: Vec4f32 = @splat(self.b2);
        const a1: Vec4f32 = @splat(self.a1);
        const a2: Vec4f32 = @splat(self.a2);
        var z1 = self.z1;
        var z2 = self.z2;
        for (frames) |*frame| {
            const x: Vec4f32 = frame.*;
            const p0 = b0 * x;
            const y = p0 + z1;
            const p1 = b1 * x;
            const q1 = a1 * y;
            z1 = (p1 - q1) + z2;
            const p2 = b2 * x;
            const q2 = a2 * y;
            z2 = p2 - q2;
            frame.* = y;
        }
        self.z1 = z1;
        self.z2 = z2;
    }
};

/// Scalar reference for 4-channel `f32` biquad matching `Biquad4ChF32Vec` bit-for-bit.
pub const BiquadF32Scalar = struct {
    b0: f32 = 1.0,
    b1: f32 = 0.0,
    b2: f32 = 0.0,
    a1: f32 = 0.0,
    a2: f32 = 0.0,
    z1: f32 = 0.0,
    z2: f32 = 0.0,

    pub fn init(coeffs: biquad.CoeffsF64) BiquadF32Scalar {
        return .{
            .b0 = @floatCast(coeffs.b0),
            .b1 = @floatCast(coeffs.b1),
            .b2 = @floatCast(coeffs.b2),
            .a1 = @floatCast(coeffs.a1),
            .a2 = @floatCast(coeffs.a2),
        };
    }

    pub inline fn processSample(self: *BiquadF32Scalar, x: f32) f32 {
        const p0 = self.b0 * x;
        const y = p0 + self.z1;
        const p1 = self.b1 * x;
        const q1 = self.a1 * y;
        self.z1 = (p1 - q1) + self.z2;
        const p2 = self.b2 * x;
        const q2 = self.a2 * y;
        self.z2 = p2 - q2;
        return y;
    }
};

pub fn biquad4ChF32Scalar(filters: *[4]BiquadF32Scalar, frames: [][4]f32) void {
    for (frames) |*frame| {
        for (0..4) |ch| {
            frame[ch] = filters[ch].processSample(frame[ch]);
        }
    }
}

/// Stereo lockstep `@Vector(2, f64)` biquad filter. Bit-exact with `biquad.StereoBiquadF64`.
pub const StereoBiquadF64Vec = struct {
    coeffs: biquad.CoeffsF64 = biquad.CoeffsF64.bypass(),
    z1: Vec2f64 = @splat(0.0),
    z2: Vec2f64 = @splat(0.0),

    pub fn init(coeffs: biquad.CoeffsF64) StereoBiquadF64Vec {
        return .{ .coeffs = coeffs, .z1 = @splat(0.0), .z2 = @splat(0.0) };
    }

    pub fn reset(self: *StereoBiquadF64Vec) void {
        self.z1 = @splat(0.0);
        self.z2 = @splat(0.0);
    }

    pub fn processFrames(self: *StereoBiquadF64Vec, frames: [][2]f64) void {
        const b0: Vec2f64 = @splat(self.coeffs.b0);
        const b1: Vec2f64 = @splat(self.coeffs.b1);
        const b2: Vec2f64 = @splat(self.coeffs.b2);
        const a1: Vec2f64 = @splat(self.coeffs.a1);
        const a2: Vec2f64 = @splat(self.coeffs.a2);
        var z1 = self.z1;
        var z2 = self.z2;
        for (frames) |*frame| {
            const x: Vec2f64 = frame.*;
            const y = b0 * x + z1;
            z1 = (b1 * x - a1 * y) + z2;
            z2 = b2 * x - a2 * y;
            frame.* = y;
        }
        self.z1 = z1;
        self.z2 = z2;
    }
};

/// 10-band stereo parametric EQ using `@Vector(2, f64)` SIMD lanes.
pub const ParametricEq10StereoVec = struct {
    sample_rate_hz: f64,
    preamp_linear: f64 = 1.0,
    enabled: [10]bool = @splat(false),
    bands: [10]StereoBiquadF64Vec = undefined,

    pub fn initFromScalar(eq: *const biquad.ParametricEq10F64) ParametricEq10StereoVec {
        var out: ParametricEq10StereoVec = .{
            .sample_rate_hz = eq.sample_rate_hz,
            .preamp_linear = eq.preamp_linear,
        };
        for (0..10) |i| {
            out.enabled[i] = eq.specs[i].enabled and eq.specs[i].kind != .bypass;
            out.bands[i] = StereoBiquadF64Vec.init(eq.bands[i].coeffs);
        }
        return out;
    }

    pub fn processFrames(self: *ParametricEq10StereoVec, frames: [][2]f64) void {
        const pre: Vec2f64 = @splat(self.preamp_linear);
        for (frames) |*frame| {
            const v: Vec2f64 = frame.*;
            frame.* = v * pre;
        }
        for (&self.bands, self.enabled) |*band, active| {
            if (active) band.processFrames(frames);
        }
    }
};

/// Scalar FIR dot product in `f64`.
pub fn firDotF64Scalar(samples: []const f64, coeffs: []const f64) f64 {
    const n = @min(samples.len, coeffs.len);
    var acc: f64 = 0.0;
    for (0..n) |i| {
        acc += samples[i] * coeffs[i];
    }
    return acc;
}

/// Vectorized 2-lane `f64` FIR dot product (`@Vector(2, f64)`).
pub fn firDotF64Vec(samples: []const f64, coeffs: []const f64) f64 {
    const n = @min(samples.len, coeffs.len);
    var acc: Vec2f64 = @splat(0.0);
    var i: usize = 0;
    while (i + 2 <= n) : (i += 2) {
        const s: Vec2f64 = samples[i..][0..2].*;
        const c: Vec2f64 = coeffs[i..][0..2].*;
        acc += s * c;
    }
    var sum = acc[0] + acc[1];
    while (i < n) : (i += 1) {
        sum += samples[i] * coeffs[i];
    }
    return sum;
}

/// Parity and noise-floor comparison metrics between scalar and vectorized outputs.
pub const ParityReport = struct {
    total_samples: usize,
    exact_matches: usize,
    max_abs_error: f64,
    noise_floor_db: f64,

    pub fn isBitExact(self: ParityReport) bool {
        return self.exact_matches == self.total_samples and self.max_abs_error == 0.0;
    }
};

pub fn verifyParityQ31(scalar: []const i32, vec: []const i32) ParityReport {
    const n = @min(scalar.len, vec.len);
    var exact: usize = 0;
    var max_err: f64 = 0.0;
    var err2: f64 = 0.0;
    var sig2: f64 = 0.0;
    for (0..n) |i| {
        if (scalar[i] == vec[i]) exact += 1;
        const sf = biquad.q31ToF64(scalar[i]);
        const vf = biquad.q31ToF64(vec[i]);
        const d = @abs(sf - vf);
        if (d > max_err) max_err = d;
        err2 += d * d;
        sig2 += sf * sf;
    }
    const nf_db = if (err2 == 0.0) -math.inf(f64) else 10.0 * @log10(err2 / @max(sig2, 1e-30));
    return .{
        .total_samples = n,
        .exact_matches = exact,
        .max_abs_error = max_err,
        .noise_floor_db = nf_db,
    };
}

pub fn verifyParityF64(scalar: []const f64, vec: []const f64) ParityReport {
    const n = @min(scalar.len, vec.len);
    var exact: usize = 0;
    var max_err: f64 = 0.0;
    var err2: f64 = 0.0;
    var sig2: f64 = 0.0;
    for (0..n) |i| {
        if (@as(u64, @bitCast(scalar[i])) == @as(u64, @bitCast(vec[i]))) exact += 1;
        const d = @abs(scalar[i] - vec[i]);
        if (d > max_err) max_err = d;
        err2 += d * d;
        sig2 += scalar[i] * scalar[i];
    }
    const nf_db = if (err2 == 0.0) -math.inf(f64) else 10.0 * @log10(err2 / @max(sig2, 1e-30));
    return .{
        .total_samples = n,
        .exact_matches = exact,
        .max_abs_error = max_err,
        .noise_floor_db = nf_db,
    };
}

test "applyGainQ31Vec and mixAddQ31Vec are bit-exact with scalar including tail and saturation" {
    var src_a: [259]i32 = undefined;
    var src_b: [259]i32 = undefined;
    for (0..src_a.len) |i| {
        const phase = @as(f64, @floatFromInt(i)) * 0.13;
        src_a[i] = biquad.f64ToQ31(0.95 * @sin(phase));
        src_b[i] = biquad.f64ToQ31(0.90 * @cos(phase * 1.7));
    }
    src_a[0] = math.minInt(i32);
    src_b[0] = math.minInt(i32);
    src_a[1] = math.maxInt(i32);
    src_b[1] = math.maxInt(i32);

    var out_s: [259]i32 = undefined;
    var out_v: [259]i32 = undefined;
    const g1 = biquad.f64ToQ31(0.75);
    const g2 = biquad.f64ToQ31(0.65);

    applyGainQ31Scalar(&out_s, &src_a, g1);
    applyGainQ31Vec(&out_v, &src_a, g1);
    try std.testing.expect(verifyParityQ31(&out_s, &out_v).isBitExact());

    mixAddQ31Scalar(&out_s, &src_a, &src_b, g1, g2);
    mixAddQ31Vec(&out_v, &src_a, &src_b, g1, g2);
    try std.testing.expect(verifyParityQ31(&out_s, &out_v).isBitExact());
}

test "Biquad4ChQ31Vec is bit-exact with four scalar BiquadQ31 channels" {
    const c = (try biquad.CoeffsF64.peakingEq(48000.0, 1200.0, 1.8, 9.0)).toQ31();
    var scalar_bank: [4]biquad.BiquadQ31 = .{
        biquad.BiquadQ31.init(c),
        biquad.BiquadQ31.init(c),
        biquad.BiquadQ31.init(c),
        biquad.BiquadQ31.init(c),
    };
    var vec_bank = Biquad4ChQ31Vec.init(c);

    var buf_s: [256][4]i32 = undefined;
    var buf_v: [256][4]i32 = undefined;
    for (0..256) |i| {
        for (0..4) |ch| {
            const x = 0.4 * @sin(2.0 * math.pi * (400.0 + @as(f64, @floatFromInt(ch)) * 350.0) * @as(f64, @floatFromInt(i)) / 48000.0);
            const q = biquad.f64ToQ31(x);
            buf_s[i][ch] = q;
            buf_v[i][ch] = q;
        }
    }
    biquad4ChQ31Scalar(&scalar_bank, &buf_s);
    vec_bank.processBlock(&buf_v);

    for (0..256) |i| {
        for (0..4) |ch| {
            try std.testing.expectEqual(buf_s[i][ch], buf_v[i][ch]);
        }
    }
}

test "Biquad4ChF32Vec and StereoBiquadF64Vec match scalar references bit-for-bit" {
    const c = try biquad.CoeffsF64.lowShelf(48000.0, 150.0, 0.70710678, 6.0);
    var f32_s: [4]BiquadF32Scalar = .{
        BiquadF32Scalar.init(c),
        BiquadF32Scalar.init(c),
        BiquadF32Scalar.init(c),
        BiquadF32Scalar.init(c),
    };
    var f32_v = Biquad4ChF32Vec.init(c);
    var frames_s: [128][4]f32 = undefined;
    var frames_v: [128][4]f32 = undefined;
    for (0..128) |i| {
        for (0..4) |ch| {
            const x: f32 = @floatCast(0.35 * @sin(@as(f64, @floatFromInt(i + ch * 17)) * 0.11));
            frames_s[i][ch] = x;
            frames_v[i][ch] = x;
        }
    }
    biquad4ChF32Scalar(&f32_s, &frames_s);
    f32_v.processBlock(&frames_v);
    for (0..128) |i| {
        for (0..4) |ch| {
            try std.testing.expectEqual(@as(u32, @bitCast(frames_s[i][ch])), @as(u32, @bitCast(frames_v[i][ch])));
        }
    }

    var st_s = biquad.StereoBiquadF64.init(c);
    var st_v = StereoBiquadF64Vec.init(c);
    var st_frames_s: [128][2]f64 = undefined;
    var st_frames_v: [128][2]f64 = undefined;
    for (0..128) |i| {
        const l = 0.5 * @sin(@as(f64, @floatFromInt(i)) * 0.08);
        const r = 0.5 * @cos(@as(f64, @floatFromInt(i)) * 0.17);
        st_frames_s[i] = .{ l, r };
        st_frames_v[i] = .{ l, r };
    }
    st_s.processFrames(&st_frames_s);
    st_v.processFrames(&st_frames_v);
    for (0..128) |i| {
        try std.testing.expectEqual(@as(u64, @bitCast(st_frames_s[i][0])), @as(u64, @bitCast(st_frames_v[i][0])));
        try std.testing.expectEqual(@as(u64, @bitCast(st_frames_s[i][1])), @as(u64, @bitCast(st_frames_v[i][1])));
    }
}

test "firDotF64Vec noise floor against scalar is below -300 dB" {
    var x: [129]f64 = undefined;
    var h: [129]f64 = undefined;
    for (0..129) |i| {
        const fi: f64 = @floatFromInt(i);
        x[i] = @sin(fi * 0.21);
        h[i] = @cos(fi * 0.09) / 64.0;
    }
    const s = firDotF64Scalar(&x, &h);
    const v = firDotF64Vec(&x, &h);
    const err_db = 20.0 * @log10(@max(@abs(s - v), 1e-20) / @max(@abs(s), 1e-20));
    try std.testing.expect(err_db < -300.0);
}
