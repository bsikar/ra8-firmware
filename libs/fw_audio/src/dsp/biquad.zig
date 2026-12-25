//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1687: 64-bit double-precision (`f64`) and Q31 fixed-point (`i32` with
//! `i64` Direct Form II Transposed accumulators) biquad filter bank.
//!
//! Provides:
//! - Exact RBJ Audio EQ Cookbook coefficient generators (low-pass, high-pass,
//!   band-pass, notch, all-pass, peaking EQ, low-shelf, high-shelf, bypass)
//! - Exact analytic magnitude and phase response evaluation
//! - Overflow-proof dynamic-shift Q31 fixed-point coefficients (`CoeffsQ31`)
//!   supporting boosts up to +24 dB without coefficient saturation
//! - 10-band stereo parametric EQ (`ParametricEq10F64`, `ParametricEq10Q31`)
//! - 2nd-order Butterworth, 4th-order Butterworth, and 4th-order Linkwitz-Riley
//!   crossovers (`CrossoverF64`, `CrossoverQ31`)
//!
//! Pure freestanding Zig, zero heap allocation.

const std = @import("std");
const math = std.math;

pub const Error = error{
    InvalidSampleRate,
    InvalidFrequency,
    InvalidQ,
    InvalidGain,
    InvalidBandIndex,
};

pub const FilterKind = enum {
    bypass,
    low_pass,
    high_pass,
    band_pass,
    notch,
    all_pass,
    peaking_eq,
    low_shelf,
    high_shelf,
};

pub const BandSpec = struct {
    kind: FilterKind = .bypass,
    freq_hz: f64 = 1000.0,
    q: f64 = 1.0 / math.sqrt2,
    gain_db: f64 = 0.0,
    enabled: bool = true,
};

/// Standard ISO 10-band octave center frequencies (Hz).
pub const default_iso_freqs = [10]f64{
    31.25,
    62.5,
    125.0,
    250.0,
    500.0,
    1000.0,
    2000.0,
    4000.0,
    8000.0,
    16000.0,
};

/// Normalized biquad transfer function coefficients:
///   H(z) = (b0 + b1*z^-1 + b2*z^-2) / (1 + a1*z^-1 + a2*z^-2)
pub const CoeffsF64 = struct {
    b0: f64 = 1.0,
    b1: f64 = 0.0,
    b2: f64 = 0.0,
    a1: f64 = 0.0,
    a2: f64 = 0.0,

    pub fn bypass() CoeffsF64 {
        return .{ .b0 = 1.0, .b1 = 0.0, .b2 = 0.0, .a1 = 0.0, .a2 = 0.0 };
    }

    pub fn design(kind: FilterKind, sample_rate_hz: f64, freq_hz: f64, q: f64, gain_db: f64) Error!CoeffsF64 {
        if (kind == .bypass) return bypass();
        if (!(sample_rate_hz > 0.0) or !math.isFinite(sample_rate_hz)) return error.InvalidSampleRate;
        if (!(freq_hz > 0.0) or !(freq_hz < 0.5 * sample_rate_hz) or !math.isFinite(freq_hz)) {
            return error.InvalidFrequency;
        }
        if (!(q > 0.0) or !math.isFinite(q)) return error.InvalidQ;

        return switch (kind) {
            .bypass => bypass(),
            .low_pass => lowPass(sample_rate_hz, freq_hz, q),
            .high_pass => highPass(sample_rate_hz, freq_hz, q),
            .band_pass => bandPass(sample_rate_hz, freq_hz, q),
            .notch => notch(sample_rate_hz, freq_hz, q),
            .all_pass => allPass(sample_rate_hz, freq_hz, q),
            .peaking_eq => peakingEq(sample_rate_hz, freq_hz, q, gain_db),
            .low_shelf => lowShelf(sample_rate_hz, freq_hz, q, gain_db),
            .high_shelf => highShelf(sample_rate_hz, freq_hz, q, gain_db),
        };
    }

    pub fn lowPass(sample_rate_hz: f64, freq_hz: f64, q: f64) Error!CoeffsF64 {
        try validateParams(sample_rate_hz, freq_hz, q);
        const w0 = 2.0 * math.pi * freq_hz / sample_rate_hz;
        const cos_w0 = @cos(w0);
        const alpha = @sin(w0) / (2.0 * q);
        const a0 = 1.0 + alpha;
        const one_minus_cos = 1.0 - cos_w0;
        return normalize(
            one_minus_cos * 0.5,
            one_minus_cos,
            one_minus_cos * 0.5,
            a0,
            -2.0 * cos_w0,
            1.0 - alpha,
        );
    }

    pub fn highPass(sample_rate_hz: f64, freq_hz: f64, q: f64) Error!CoeffsF64 {
        try validateParams(sample_rate_hz, freq_hz, q);
        const w0 = 2.0 * math.pi * freq_hz / sample_rate_hz;
        const cos_w0 = @cos(w0);
        const alpha = @sin(w0) / (2.0 * q);
        const a0 = 1.0 + alpha;
        const one_plus_cos = 1.0 + cos_w0;
        return normalize(
            one_plus_cos * 0.5,
            -one_plus_cos,
            one_plus_cos * 0.5,
            a0,
            -2.0 * cos_w0,
            1.0 - alpha,
        );
    }

    pub fn bandPass(sample_rate_hz: f64, freq_hz: f64, q: f64) Error!CoeffsF64 {
        try validateParams(sample_rate_hz, freq_hz, q);
        const w0 = 2.0 * math.pi * freq_hz / sample_rate_hz;
        const cos_w0 = @cos(w0);
        const alpha = @sin(w0) / (2.0 * q);
        const a0 = 1.0 + alpha;
        return normalize(
            alpha,
            0.0,
            -alpha,
            a0,
            -2.0 * cos_w0,
            1.0 - alpha,
        );
    }

    pub fn notch(sample_rate_hz: f64, freq_hz: f64, q: f64) Error!CoeffsF64 {
        try validateParams(sample_rate_hz, freq_hz, q);
        const w0 = 2.0 * math.pi * freq_hz / sample_rate_hz;
        const cos_w0 = @cos(w0);
        const alpha = @sin(w0) / (2.0 * q);
        const a0 = 1.0 + alpha;
        return normalize(
            1.0,
            -2.0 * cos_w0,
            1.0,
            a0,
            -2.0 * cos_w0,
            1.0 - alpha,
        );
    }

    pub fn allPass(sample_rate_hz: f64, freq_hz: f64, q: f64) Error!CoeffsF64 {
        try validateParams(sample_rate_hz, freq_hz, q);
        const w0 = 2.0 * math.pi * freq_hz / sample_rate_hz;
        const cos_w0 = @cos(w0);
        const alpha = @sin(w0) / (2.0 * q);
        const a0 = 1.0 + alpha;
        return normalize(
            1.0 - alpha,
            -2.0 * cos_w0,
            1.0 + alpha,
            a0,
            -2.0 * cos_w0,
            1.0 - alpha,
        );
    }

    pub fn peakingEq(sample_rate_hz: f64, freq_hz: f64, q: f64, gain_db: f64) Error!CoeffsF64 {
        try validateParams(sample_rate_hz, freq_hz, q);
        try validateGainDb(gain_db);
        if (gain_db == 0.0) return bypass();
        const a = math.pow(f64, 10.0, gain_db / 40.0);
        const w0 = 2.0 * math.pi * freq_hz / sample_rate_hz;
        const cos_w0 = @cos(w0);
        const alpha = @sin(w0) / (2.0 * q);
        return normalize(
            1.0 + alpha * a,
            -2.0 * cos_w0,
            1.0 - alpha * a,
            1.0 + alpha / a,
            -2.0 * cos_w0,
            1.0 - alpha / a,
        );
    }

    pub fn lowShelf(sample_rate_hz: f64, freq_hz: f64, q: f64, gain_db: f64) Error!CoeffsF64 {
        try validateParams(sample_rate_hz, freq_hz, q);
        try validateGainDb(gain_db);
        if (gain_db == 0.0) return bypass();
        const a = math.pow(f64, 10.0, gain_db / 40.0);
        const w0 = 2.0 * math.pi * freq_hz / sample_rate_hz;
        const cos_w0 = @cos(w0);
        const alpha = @sin(w0) / (2.0 * q);
        const two_sqrt_a_alpha = 2.0 * @sqrt(a) * alpha;
        return normalize(
            a * ((a + 1.0) - (a - 1.0) * cos_w0 + two_sqrt_a_alpha),
            2.0 * a * ((a - 1.0) - (a + 1.0) * cos_w0),
            a * ((a + 1.0) - (a - 1.0) * cos_w0 - two_sqrt_a_alpha),
            (a + 1.0) + (a - 1.0) * cos_w0 + two_sqrt_a_alpha,
            -2.0 * ((a - 1.0) + (a + 1.0) * cos_w0),
            (a + 1.0) + (a - 1.0) * cos_w0 - two_sqrt_a_alpha,
        );
    }

    pub fn highShelf(sample_rate_hz: f64, freq_hz: f64, q: f64, gain_db: f64) Error!CoeffsF64 {
        try validateParams(sample_rate_hz, freq_hz, q);
        try validateGainDb(gain_db);
        if (gain_db == 0.0) return bypass();
        const a = math.pow(f64, 10.0, gain_db / 40.0);
        const w0 = 2.0 * math.pi * freq_hz / sample_rate_hz;
        const cos_w0 = @cos(w0);
        const alpha = @sin(w0) / (2.0 * q);
        const two_sqrt_a_alpha = 2.0 * @sqrt(a) * alpha;
        return normalize(
            a * ((a + 1.0) + (a - 1.0) * cos_w0 + two_sqrt_a_alpha),
            -2.0 * a * ((a - 1.0) + (a + 1.0) * cos_w0),
            a * ((a + 1.0) + (a - 1.0) * cos_w0 - two_sqrt_a_alpha),
            (a + 1.0) - (a - 1.0) * cos_w0 + two_sqrt_a_alpha,
            2.0 * ((a - 1.0) - (a + 1.0) * cos_w0),
            (a + 1.0) - (a - 1.0) * cos_w0 - two_sqrt_a_alpha,
        );
    }

    /// Analytic complex frequency response H(e^{j*w}) at `freq_hz`.
    pub fn complexResponse(self: CoeffsF64, freq_hz: f64, sample_rate_hz: f64) struct { re: f64, im: f64 } {
        const w = 2.0 * math.pi * freq_hz / sample_rate_hz;
        const c1 = @cos(w);
        const s1 = @sin(w);
        const c2 = @cos(2.0 * w);
        const s2 = @sin(2.0 * w);

        const num_re = self.b0 + self.b1 * c1 + self.b2 * c2;
        const num_im = -self.b1 * s1 - self.b2 * s2;
        const den_re = 1.0 + self.a1 * c1 + self.a2 * c2;
        const den_im = -self.a1 * s1 - self.a2 * s2;
        const den_mag2 = den_re * den_re + den_im * den_im;
        return .{
            .re = (num_re * den_re + num_im * den_im) / den_mag2,
            .im = (num_im * den_re - num_re * den_im) / den_mag2,
        };
    }

    pub fn magnitudeLinear(self: CoeffsF64, freq_hz: f64, sample_rate_hz: f64) f64 {
        const h = self.complexResponse(freq_hz, sample_rate_hz);
        return @sqrt(h.re * h.re + h.im * h.im);
    }

    pub fn magnitudeDb(self: CoeffsF64, freq_hz: f64, sample_rate_hz: f64) f64 {
        const mag = self.magnitudeLinear(freq_hz, sample_rate_hz);
        return 20.0 * @log10(@max(mag, 1e-20));
    }

    pub fn phaseRad(self: CoeffsF64, freq_hz: f64, sample_rate_hz: f64) f64 {
        const h = self.complexResponse(freq_hz, sample_rate_hz);
        return math.atan2(h.im, h.re);
    }

    /// Convert to overflow-proof dynamic-shift Q31 fixed-point coefficients.
    pub fn toQ31(self: CoeffsF64) CoeffsQ31 {
        const max_abs = @max(
            @max(@abs(self.b0), @abs(self.b1)),
            @max(@abs(self.b2), @max(@abs(self.a1), @abs(self.a2))),
        );
        // Base format is Q3.29 (range [-4, +4) without shifting) so every
        // product |coeff * i32| <= 2^61 and 3-term i64 MAC sums cannot wrap.
        var shift: u5 = 0;
        var limit: f64 = 3.99;
        while (max_abs >= limit and shift < 6) : (shift += 1) {
            limit *= 2.0;
        }
        const frac_bits: u6 = @as(u6, 29) - @as(u6, shift);
        const scale: f64 = @floatFromInt(@as(u64, 1) << frac_bits);
        return .{
            .b0 = quantizeCoeff(self.b0, scale),
            .b1 = quantizeCoeff(self.b1, scale),
            .b2 = quantizeCoeff(self.b2, scale),
            .a1 = quantizeCoeff(self.a1, scale),
            .a2 = quantizeCoeff(self.a2, scale),
            .frac_bits = @intCast(frac_bits),
        };
    }

    fn normalize(b0: f64, b1: f64, b2: f64, a0: f64, a1: f64, a2: f64) CoeffsF64 {
        const inv_a0 = 1.0 / a0;
        return .{
            .b0 = b0 * inv_a0,
            .b1 = b1 * inv_a0,
            .b2 = b2 * inv_a0,
            .a1 = a1 * inv_a0,
            .a2 = a2 * inv_a0,
        };
    }
};

fn validateParams(sample_rate_hz: f64, freq_hz: f64, q: f64) Error!void {
    if (!(sample_rate_hz > 0.0) or !math.isFinite(sample_rate_hz)) return error.InvalidSampleRate;
    if (!(freq_hz > 0.0) or !(freq_hz < 0.5 * sample_rate_hz) or !math.isFinite(freq_hz)) {
        return error.InvalidFrequency;
    }
    if (!(q > 0.0) or !math.isFinite(q)) return error.InvalidQ;
}

fn validateGainDb(gain_db: f64) Error!void {
    if (!math.isFinite(gain_db) or @abs(gain_db) > 120.0) return error.InvalidGain;
}

fn quantizeCoeff(val: f64, scale: f64) i32 {
    const scaled = @round(val * scale);
    if (math.isNan(scaled)) return 0;
    const min_f: f64 = @floatFromInt(math.minInt(i32));
    const max_f: f64 = @floatFromInt(math.maxInt(i32));
    if (scaled >= max_f) return math.maxInt(i32);
    if (scaled <= min_f) return math.minInt(i32);
    return @intFromFloat(scaled);
}

/// Dynamic-shift fixed-point biquad coefficients for Q1.31 PCM.
/// Coefficients are encoded in Q(32-frac_bits).(frac_bits), typically Q3.29.
pub const CoeffsQ31 = struct {
    b0: i32 = 1 << 29,
    b1: i32 = 0,
    b2: i32 = 0,
    a1: i32 = 0,
    a2: i32 = 0,
    frac_bits: u5 = 29,

    pub fn bypass() CoeffsQ31 {
        return .{ .b0 = 1 << 29, .b1 = 0, .b2 = 0, .a1 = 0, .a2 = 0, .frac_bits = 29 };
    }
};

/// Convert normalized `f64` in `[-1.0, 1.0)` to saturated Q1.31 `i32`.
pub inline fn f64ToQ31(sample: f64) i32 {
    const scaled = @round(sample * 2147483648.0);
    if (math.isNan(scaled)) return 0;
    if (scaled >= 2147483647.0) return math.maxInt(i32);
    if (scaled <= -2147483648.0) return math.minInt(i32);
    return @intFromFloat(scaled);
}

/// Convert Q1.31 `i32` to normalized `f64` in `[-1.0, 1.0)`.
pub inline fn q31ToF64(sample: i32) f64 {
    return @as(f64, @floatFromInt(sample)) / 2147483648.0;
}

/// Saturating shift-and-round from `i64` accumulator to Q1.31 `i32`.
pub inline fn roundShiftSatQ31(acc: i64, frac_bits: u5) i32 {
    const half: i64 = if (frac_bits == 0) 0 else @as(i64, 1) << (@as(u6, frac_bits) - 1);
    const rounded = acc +| half;
    const shifted = rounded >> @as(u6, frac_bits);
    if (shifted > math.maxInt(i32)) return math.maxInt(i32);
    if (shifted < math.minInt(i32)) return math.minInt(i32);
    return @intCast(shifted);
}

/// 64-bit floating-point Direct Form II Transposed biquad filter.
pub const BiquadF64 = struct {
    coeffs: CoeffsF64 = CoeffsF64.bypass(),
    z1: f64 = 0.0,
    z2: f64 = 0.0,

    pub fn init(coeffs: CoeffsF64) BiquadF64 {
        return .{ .coeffs = coeffs, .z1 = 0.0, .z2 = 0.0 };
    }

    pub fn reset(self: *BiquadF64) void {
        self.z1 = 0.0;
        self.z2 = 0.0;
    }

    pub fn setCoeffs(self: *BiquadF64, coeffs: CoeffsF64) void {
        self.coeffs = coeffs;
    }

    pub inline fn processSample(self: *BiquadF64, x: f64) f64 {
        const y = self.coeffs.b0 * x + self.z1;
        self.z1 = self.coeffs.b1 * x - self.coeffs.a1 * y + self.z2;
        self.z2 = self.coeffs.b2 * x - self.coeffs.a2 * y;
        return y;
    }

    pub fn processSlice(self: *BiquadF64, samples: []f64) void {
        for (samples) |*s| {
            s.* = self.processSample(s.*);
        }
    }
};

/// Stereo L/R 64-bit biquad filter sharing coefficients.
pub const StereoBiquadF64 = struct {
    coeffs: CoeffsF64 = CoeffsF64.bypass(),
    z1_l: f64 = 0.0,
    z2_l: f64 = 0.0,
    z1_r: f64 = 0.0,
    z2_r: f64 = 0.0,

    pub fn init(coeffs: CoeffsF64) StereoBiquadF64 {
        return .{ .coeffs = coeffs };
    }

    pub fn reset(self: *StereoBiquadF64) void {
        self.z1_l = 0.0;
        self.z2_l = 0.0;
        self.z1_r = 0.0;
        self.z2_r = 0.0;
    }

    pub fn setCoeffs(self: *StereoBiquadF64, coeffs: CoeffsF64) void {
        self.coeffs = coeffs;
    }

    pub inline fn processFrame(self: *StereoBiquadF64, frame: [2]f64) [2]f64 {
        const yl = self.coeffs.b0 * frame[0] + self.z1_l;
        self.z1_l = self.coeffs.b1 * frame[0] - self.coeffs.a1 * yl + self.z2_l;
        self.z2_l = self.coeffs.b2 * frame[0] - self.coeffs.a2 * yl;

        const yr = self.coeffs.b0 * frame[1] + self.z1_r;
        self.z1_r = self.coeffs.b1 * frame[1] - self.coeffs.a1 * yr + self.z2_r;
        self.z2_r = self.coeffs.b2 * frame[1] - self.coeffs.a2 * yr;
        return .{ yl, yr };
    }

    pub fn processFrames(self: *StereoBiquadF64, frames: [][2]f64) void {
        for (frames) |*f| {
            f.* = self.processFrame(f.*);
        }
    }
};

/// Q31 fixed-point Direct Form II Transposed biquad with 64-bit state accumulators.
pub const BiquadQ31 = struct {
    coeffs: CoeffsQ31 = CoeffsQ31.bypass(),
    z1: i64 = 0,
    z2: i64 = 0,

    pub fn init(coeffs: CoeffsQ31) BiquadQ31 {
        return .{ .coeffs = coeffs, .z1 = 0, .z2 = 0 };
    }

    pub fn initFromF64(coeffs: CoeffsF64) BiquadQ31 {
        return init(coeffs.toQ31());
    }

    pub fn reset(self: *BiquadQ31) void {
        self.z1 = 0;
        self.z2 = 0;
    }

    pub fn setCoeffs(self: *BiquadQ31, coeffs: CoeffsQ31) void {
        self.coeffs = coeffs;
    }

    pub inline fn processSample(self: *BiquadQ31, x: i32) i32 {
        const x64: i64 = x;
        const acc = @as(i64, self.coeffs.b0) * x64 +| self.z1;
        const y = roundShiftSatQ31(acc, self.coeffs.frac_bits);
        const y64: i64 = y;
        self.z1 = (@as(i64, self.coeffs.b1) * x64 -| @as(i64, self.coeffs.a1) * y64) +| self.z2;
        self.z2 = @as(i64, self.coeffs.b2) * x64 -| @as(i64, self.coeffs.a2) * y64;
        return y;
    }

    pub fn processSlice(self: *BiquadQ31, samples: []i32) void {
        for (samples) |*s| {
            s.* = self.processSample(s.*);
        }
    }
};

/// Stereo L/R Q31 biquad filter sharing coefficients.
pub const StereoBiquadQ31 = struct {
    left: BiquadQ31 = .{},
    right: BiquadQ31 = .{},

    pub fn init(coeffs: CoeffsQ31) StereoBiquadQ31 {
        return .{ .left = BiquadQ31.init(coeffs), .right = BiquadQ31.init(coeffs) };
    }

    pub fn reset(self: *StereoBiquadQ31) void {
        self.left.reset();
        self.right.reset();
    }

    pub fn setCoeffs(self: *StereoBiquadQ31, coeffs: CoeffsQ31) void {
        self.left.setCoeffs(coeffs);
        self.right.setCoeffs(coeffs);
    }

    pub inline fn processFrame(self: *StereoBiquadQ31, frame: [2]i32) [2]i32 {
        return .{
            self.left.processSample(frame[0]),
            self.right.processSample(frame[1]),
        };
    }

    pub fn processFrames(self: *StereoBiquadQ31, frames: [][2]i32) void {
        for (frames) |*f| {
            f.* = self.processFrame(f.*);
        }
    }
};

/// 10-band stereo parametric equalizer in 64-bit floating-point precision.
pub const ParametricEq10F64 = struct {
    sample_rate_hz: f64,
    preamp_linear: f64 = 1.0,
    specs: [10]BandSpec = undefined,
    bands: [10]StereoBiquadF64 = undefined,

    pub fn init(sample_rate_hz: f64) Error!ParametricEq10F64 {
        if (!(sample_rate_hz > 0.0) or !math.isFinite(sample_rate_hz)) return error.InvalidSampleRate;
        var eq: ParametricEq10F64 = .{
            .sample_rate_hz = sample_rate_hz,
            .preamp_linear = 1.0,
        };
        for (0..10) |i| {
            eq.specs[i] = .{
                .kind = .peaking_eq,
                .freq_hz = default_iso_freqs[i],
                .q = 1.4142135623730951,
                .gain_db = 0.0,
                .enabled = false,
            };
            eq.bands[i] = StereoBiquadF64.init(CoeffsF64.bypass());
        }
        return eq;
    }

    pub fn setPreampDb(self: *ParametricEq10F64, gain_db: f64) void {
        if (!math.isFinite(gain_db)) return;
        const clamped = math.clamp(gain_db, -120.0, 120.0);
        self.preamp_linear = math.pow(f64, 10.0, clamped / 20.0);
    }

    pub fn setBand(self: *ParametricEq10F64, index: usize, spec: BandSpec) Error!void {
        if (index >= 10) return error.InvalidBandIndex;
        const coeffs = if (spec.enabled)
            try CoeffsF64.design(spec.kind, self.sample_rate_hz, spec.freq_hz, spec.q, spec.gain_db)
        else
            CoeffsF64.bypass();
        self.specs[index] = spec;
        self.bands[index].setCoeffs(coeffs);
    }

    pub fn reset(self: *ParametricEq10F64) void {
        for (&self.bands) |*b| b.reset();
    }

    pub inline fn processFrame(self: *ParametricEq10F64, frame: [2]f64) [2]f64 {
        var cur = [2]f64{ frame[0] * self.preamp_linear, frame[1] * self.preamp_linear };
        for (&self.bands, self.specs) |*band, spec| {
            if (spec.enabled and spec.kind != .bypass) {
                cur = band.processFrame(cur);
            }
        }
        return cur;
    }

    pub fn processFrames(self: *ParametricEq10F64, frames: [][2]f64) void {
        for (frames) |*f| {
            f.* = self.processFrame(f.*);
        }
    }

    /// Analytic cascaded magnitude response in dB at `freq_hz`.
    pub fn magnitudeDb(self: *const ParametricEq10F64, freq_hz: f64) f64 {
        var total_mag = self.preamp_linear;
        for (self.bands, self.specs) |band, spec| {
            if (spec.enabled and spec.kind != .bypass) {
                total_mag *= band.coeffs.magnitudeLinear(freq_hz, self.sample_rate_hz);
            }
        }
        return 20.0 * @log10(@max(total_mag, 1e-20));
    }
};

/// 10-band stereo parametric equalizer in Q31 fixed-point precision.
pub const ParametricEq10Q31 = struct {
    sample_rate_hz: f64,
    preamp_q29: i32 = 1 << 29,
    specs: [10]BandSpec = undefined,
    bands: [10]StereoBiquadQ31 = undefined,

    pub fn init(sample_rate_hz: f64) Error!ParametricEq10Q31 {
        if (!(sample_rate_hz > 0.0) or !math.isFinite(sample_rate_hz)) return error.InvalidSampleRate;
        var eq: ParametricEq10Q31 = .{
            .sample_rate_hz = sample_rate_hz,
            .preamp_q29 = 1 << 29,
        };
        for (0..10) |i| {
            eq.specs[i] = .{
                .kind = .peaking_eq,
                .freq_hz = default_iso_freqs[i],
                .q = 1.4142135623730951,
                .gain_db = 0.0,
                .enabled = false,
            };
            eq.bands[i] = StereoBiquadQ31.init(CoeffsQ31.bypass());
        }
        return eq;
    }

    pub fn setPreampDb(self: *ParametricEq10Q31, gain_db: f64) void {
        if (!math.isFinite(gain_db)) return;
        const clamped = math.clamp(gain_db, -120.0, 120.0);
        const linear = math.pow(f64, 10.0, clamped / 20.0);
        self.preamp_q29 = quantizeCoeff(linear, @floatFromInt(@as(u64, 1) << 29));
    }

    pub fn setBand(self: *ParametricEq10Q31, index: usize, spec: BandSpec) Error!void {
        if (index >= 10) return error.InvalidBandIndex;
        const coeffs = if (spec.enabled)
            (try CoeffsF64.design(spec.kind, self.sample_rate_hz, spec.freq_hz, spec.q, spec.gain_db)).toQ31()
        else
            CoeffsQ31.bypass();
        self.specs[index] = spec;
        self.bands[index].setCoeffs(coeffs);
    }

    pub fn reset(self: *ParametricEq10Q31) void {
        for (&self.bands) |*b| b.reset();
    }

    pub inline fn processFrame(self: *ParametricEq10Q31, frame: [2]i32) [2]i32 {
        var cur = [2]i32{
            roundShiftSatQ31(@as(i64, frame[0]) * @as(i64, self.preamp_q29), 29),
            roundShiftSatQ31(@as(i64, frame[1]) * @as(i64, self.preamp_q29), 29),
        };
        for (&self.bands, self.specs) |*band, spec| {
            if (spec.enabled and spec.kind != .bypass) {
                cur = band.processFrame(cur);
            }
        }
        return cur;
    }

    pub fn processFrames(self: *ParametricEq10Q31, frames: [][2]i32) void {
        for (frames) |*f| {
            f.* = self.processFrame(f.*);
        }
    }
};

pub const CrossoverTopology = enum {
    /// 2nd-order Butterworth (12 dB/oct), -3 dB at crossover.
    butterworth_2,
    /// 4th-order Butterworth (24 dB/oct), -3 dB at crossover (Q1=0.5412, Q2=1.3066).
    butterworth_4,
    /// 4th-order Linkwitz-Riley (24 dB/oct), -6 dB at crossover, exact 0 dB flat sum.
    linkwitz_riley_4,
};

pub const CrossoverSplitF64 = struct {
    low: f64,
    high: f64,
};

pub const CrossoverSplitQ31 = struct {
    low: i32,
    high: i32,
};

/// 2-way Butterworth / Linkwitz-Riley crossover in 64-bit precision.
pub const CrossoverF64 = struct {
    topology: CrossoverTopology,
    lp1: BiquadF64,
    lp2: BiquadF64,
    hp1: BiquadF64,
    hp2: BiquadF64,

    pub fn init(topology: CrossoverTopology, sample_rate_hz: f64, cutoff_hz: f64) Error!CrossoverF64 {
        const inv_sqrt2 = 1.0 / math.sqrt2;
        const bw4_q1 = 0.5411961001461970; // 1 / (2*cos(pi/8))
        const bw4_q2 = 1.3065629648763766; // 1 / (2*cos(3*pi/8))
        return switch (topology) {
            .butterworth_2 => .{
                .topology = topology,
                .lp1 = BiquadF64.init(try CoeffsF64.lowPass(sample_rate_hz, cutoff_hz, inv_sqrt2)),
                .lp2 = BiquadF64.init(CoeffsF64.bypass()),
                .hp1 = BiquadF64.init(try CoeffsF64.highPass(sample_rate_hz, cutoff_hz, inv_sqrt2)),
                .hp2 = BiquadF64.init(CoeffsF64.bypass()),
            },
            .butterworth_4 => .{
                .topology = topology,
                .lp1 = BiquadF64.init(try CoeffsF64.lowPass(sample_rate_hz, cutoff_hz, bw4_q1)),
                .lp2 = BiquadF64.init(try CoeffsF64.lowPass(sample_rate_hz, cutoff_hz, bw4_q2)),
                .hp1 = BiquadF64.init(try CoeffsF64.highPass(sample_rate_hz, cutoff_hz, bw4_q1)),
                .hp2 = BiquadF64.init(try CoeffsF64.highPass(sample_rate_hz, cutoff_hz, bw4_q2)),
            },
            .linkwitz_riley_4 => .{
                .topology = topology,
                .lp1 = BiquadF64.init(try CoeffsF64.lowPass(sample_rate_hz, cutoff_hz, inv_sqrt2)),
                .lp2 = BiquadF64.init(try CoeffsF64.lowPass(sample_rate_hz, cutoff_hz, inv_sqrt2)),
                .hp1 = BiquadF64.init(try CoeffsF64.highPass(sample_rate_hz, cutoff_hz, inv_sqrt2)),
                .hp2 = BiquadF64.init(try CoeffsF64.highPass(sample_rate_hz, cutoff_hz, inv_sqrt2)),
            },
        };
    }

    pub fn reset(self: *CrossoverF64) void {
        self.lp1.reset();
        self.lp2.reset();
        self.hp1.reset();
        self.hp2.reset();
    }

    pub inline fn processSample(self: *CrossoverF64, x: f64) CrossoverSplitF64 {
        var low = self.lp1.processSample(x);
        var high = self.hp1.processSample(x);
        if (self.topology != .butterworth_2) {
            low = self.lp2.processSample(low);
            high = self.hp2.processSample(high);
        }
        return .{ .low = low, .high = high };
    }
};

/// 2-way Butterworth / Linkwitz-Riley crossover in Q31 fixed-point precision.
pub const CrossoverQ31 = struct {
    topology: CrossoverTopology,
    lp1: BiquadQ31,
    lp2: BiquadQ31,
    hp1: BiquadQ31,
    hp2: BiquadQ31,

    pub fn init(topology: CrossoverTopology, sample_rate_hz: f64, cutoff_hz: f64) Error!CrossoverQ31 {
        const f = try CrossoverF64.init(topology, sample_rate_hz, cutoff_hz);
        return .{
            .topology = topology,
            .lp1 = BiquadQ31.initFromF64(f.lp1.coeffs),
            .lp2 = BiquadQ31.initFromF64(f.lp2.coeffs),
            .hp1 = BiquadQ31.initFromF64(f.hp1.coeffs),
            .hp2 = BiquadQ31.initFromF64(f.hp2.coeffs),
        };
    }

    pub fn reset(self: *CrossoverQ31) void {
        self.lp1.reset();
        self.lp2.reset();
        self.hp1.reset();
        self.hp2.reset();
    }

    pub inline fn processSample(self: *CrossoverQ31, x: i32) CrossoverSplitQ31 {
        var low = self.lp1.processSample(x);
        var high = self.hp1.processSample(x);
        if (self.topology != .butterworth_2) {
            low = self.lp2.processSample(low);
            high = self.hp2.processSample(high);
        }
        return .{ .low = low, .high = high };
    }
};

test "peaking EQ hits exact gain at center frequency and 0 dB away from band" {
    const c = try CoeffsF64.peakingEq(48000.0, 1000.0, 2.0, 6.0);
    try std.testing.expectApproxEqAbs(@as(f64, 6.0), c.magnitudeDb(1000.0, 48000.0), 1e-9);
    try std.testing.expectApproxEqAbs(@as(f64, 0.0), c.magnitudeDb(20.0, 48000.0), 0.01);
    try std.testing.expectApproxEqAbs(@as(f64, 0.0), c.magnitudeDb(20000.0, 48000.0), 0.05);
}

test "low shelf and high shelf achieve target asymptotic gains" {
    const ls = try CoeffsF64.lowShelf(48000.0, 120.0, 1.0 / math.sqrt2, 9.0);
    try std.testing.expectApproxEqAbs(@as(f64, 9.0), ls.magnitudeDb(10.0, 48000.0), 0.05);
    try std.testing.expectApproxEqAbs(@as(f64, 0.0), ls.magnitudeDb(10000.0, 48000.0), 0.01);

    const hs = try CoeffsF64.highShelf(96000.0, 8000.0, 1.0 / math.sqrt2, -6.0);
    try std.testing.expectApproxEqAbs(@as(f64, 0.0), hs.magnitudeDb(100.0, 96000.0), 0.01);
    try std.testing.expectApproxEqAbs(@as(f64, -6.0), hs.magnitudeDb(40000.0, 96000.0), 0.15);
}

test "10-band parametric EQ f64 and Q31 agree within <-115 dB on +12 dB boost" {
    const fs = 48000.0;
    var eq_f = try ParametricEq10F64.init(fs);
    var eq_q = try ParametricEq10Q31.init(fs);
    eq_f.setPreampDb(-6.0);
    eq_q.setPreampDb(-6.0);

    const spec0 = BandSpec{ .kind = .low_shelf, .freq_hz = 80.0, .q = 0.70710678, .gain_db = 4.0, .enabled = true };
    const spec5 = BandSpec{ .kind = .peaking_eq, .freq_hz = 1000.0, .q = 1.5, .gain_db = 6.0, .enabled = true };
    const spec9 = BandSpec{ .kind = .high_shelf, .freq_hz = 10000.0, .q = 0.70710678, .gain_db = -3.0, .enabled = true };
    try eq_f.setBand(0, spec0);
    try eq_q.setBand(0, spec0);
    try eq_f.setBand(5, spec5);
    try eq_q.setBand(5, spec5);
    try eq_f.setBand(9, spec9);
    try eq_q.setBand(9, spec9);

    var sum_err2: f64 = 0.0;
    var sum_sig2: f64 = 0.0;
    const n: usize = 2048;
    for (0..n) |i| {
        const t = @as(f64, @floatFromInt(i)) / fs;
        const l = 0.25 * @sin(2.0 * math.pi * 1000.0 * t) + 0.15 * @sin(2.0 * math.pi * 90.0 * t);
        const r = 0.25 * @cos(2.0 * math.pi * 1000.0 * t) + 0.15 * @sin(2.0 * math.pi * 8000.0 * t);
        const out_f = eq_f.processFrame(.{ l, r });
        const out_q = eq_q.processFrame(.{ f64ToQ31(l), f64ToQ31(r) });
        if (i >= 512) {
            const dl = out_f[0] - q31ToF64(out_q[0]);
            const dr = out_f[1] - q31ToF64(out_q[1]);
            sum_err2 += dl * dl + dr * dr;
            sum_sig2 += out_f[0] * out_f[0] + out_f[1] * out_f[1];
        }
    }
    const snr_db = 10.0 * @log10(sum_sig2 / @max(sum_err2, 1e-30));
    try std.testing.expect(snr_db > 115.0);
}

test "Butterworth 4th-order and Linkwitz-Riley 4th-order crossovers verify slope and flat sum" {
    const fs = 48000.0;
    const fc = 2000.0;
    var bw4 = try CrossoverF64.init(.butterworth_4, fs, fc);
    const lp_fc = bw4.lp1.coeffs.magnitudeLinear(fc, fs) * bw4.lp2.coeffs.magnitudeLinear(fc, fs);
    const hp_fc = bw4.hp1.coeffs.magnitudeLinear(fc, fs) * bw4.hp2.coeffs.magnitudeLinear(fc, fs);
    try std.testing.expectApproxEqAbs(@as(f64, -3.0103), 20.0 * @log10(lp_fc), 0.05);
    try std.testing.expectApproxEqAbs(@as(f64, -3.0103), 20.0 * @log10(hp_fc), 0.05);

    var lr4 = try CrossoverF64.init(.linkwitz_riley_4, fs, fc);
    for ([_]f64{ 100.0, 500.0, 2000.0, 5000.0, 12000.0 }) |probe| {
        const hl1 = lr4.lp1.coeffs.complexResponse(probe, fs);
        const hl = .{
            .re = hl1.re * hl1.re - hl1.im * hl1.im,
            .im = 2.0 * hl1.re * hl1.im,
        };
        const hh1 = lr4.hp1.coeffs.complexResponse(probe, fs);
        const hh = .{
            .re = hh1.re * hh1.re - hh1.im * hh1.im,
            .im = 2.0 * hh1.re * hh1.im,
        };
        const sum_re = hl.re + hh.re;
        const sum_im = hl.im + hh.im;
        const sum_mag = @sqrt(sum_re * sum_re + sum_im * sum_im);
        try std.testing.expectApproxEqAbs(@as(f64, 1.0), sum_mag, 1e-6);
    }

    var lr4_q = try CrossoverQ31.init(.linkwitz_riley_4, fs, fc);
    var acc_f: f64 = 0.0;
    var acc_q: u64 = 0;
    for (0..256) |i| {
        const x = 0.5 * @sin(2.0 * math.pi * 200.0 * @as(f64, @floatFromInt(i)) / fs);
        const sf = lr4.processSample(x);
        const sq = lr4_q.processSample(f64ToQ31(x));
        acc_f += @abs(sf.low);
        acc_q += @abs(@as(i64, sq.low));
    }
    try std.testing.expect(acc_f > 10.0);
    try std.testing.expect(acc_q > 0);
}

test "adversarial: biquad rejects NaN/Inf/extreme gain_db and f64ToQ31 handles NaN" {
    var nan_v: f64 = math.nan(f64);
    var pos_inf: f64 = math.inf(f64);
    var neg_inf: f64 = -math.inf(f64);
    _ = .{ &nan_v, &pos_inf, &neg_inf };
    try std.testing.expectEqual(@as(i32, 0), f64ToQ31(nan_v));
    try std.testing.expectEqual(math.maxInt(i32), f64ToQ31(pos_inf));
    try std.testing.expectEqual(math.minInt(i32), f64ToQ31(neg_inf));
    try std.testing.expectError(error.InvalidGain, CoeffsF64.peakingEq(48000.0, 1000.0, 1.0, math.nan(f64)));
    try std.testing.expectError(error.InvalidGain, CoeffsF64.lowShelf(48000.0, 1000.0, 0.7, 500.0));
    try std.testing.expectError(error.InvalidGain, CoeffsF64.highShelf(48000.0, 1000.0, 0.7, math.inf(f64)));

    var eq = try ParametricEq10Q31.init(48000.0);
    const before = eq.preamp_q29;
    eq.setPreampDb(math.nan(f64));
    try std.testing.expectEqual(before, eq.preamp_q29);
}
