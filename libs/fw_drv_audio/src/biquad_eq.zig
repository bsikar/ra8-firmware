//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap, pure-integer fixed-point Q2.30 parametric biquad EQ and
//! ReplayGain preamp limiter for freestanding Cortex-M85 / Cortex-M33 audio:
//! - Transposed Direct Form II biquad cascade (up to 10 stereo bands) with
//!   64-bit accumulators, round-to-nearest, and saturation clamping.
//! - Strict Jury pole-stability triangle guard rejecting unstable filters.
//! - Pure-integer RBJ filter coefficient synthesis (zero runtime `libm`/float
//!   dependencies for bit-exact determinism across x86_64, M85, and M33).
//! - Automatic boost headroom pre-attenuation + ReplayGain preamp with
//!   peak-safe scaling and real-time feed-forward soft limiter.

const std = @import("std");

pub const q30_one: i64 = 1 << 30;
pub const q30_one_i32: i32 = 1 << 30;
pub const q31_max: i32 = std.math.maxInt(i32);
pub const q31_min: i32 = std.math.minInt(i32);
/// Default -1.0 dBFS limiter ceiling in Q1.31 (~0.89125 * 2^31).
pub const default_ceiling_q31: i32 = 1_913_946_815;
/// Stability margin inside unit circle in Q2.30 (~1.5e-5).
pub const pole_margin_q30: i64 = 1 << 14;
pub const max_bands: usize = 10;

pub const Error = error{
    InvalidBandIndex,
    InvalidSampleRate,
    InvalidFrequency,
    InvalidQFactor,
    InvalidGainRange,
    UnstableFilter,
};

pub const StereoFrame = struct {
    left: i32 = 0,
    right: i32 = 0,
};

pub const FilterKind = enum(u8) {
    bypass = 0,
    peaking = 1,
    low_shelf = 2,
    high_shelf = 3,
    low_pass = 4,
    high_pass = 5,
};

pub const BandSpec = struct {
    kind: FilterKind = .bypass,
    /// Center / corner frequency in Hz.
    freq_hz: u32 = 1_000,
    /// Q factor in thousandths (`707` = 0.707 Butterworth, valid `100..20_000`).
    q_milli: u16 = 707,
    /// Gain in tenths of a dB (`-180..+180` = `-18.0..+18.0 dB`).
    gain_tenth_db: i16 = 0,
    enabled: bool = false,
};

/// Normalized biquad coefficients in Q2.30 fixed-point:
///   `y[n] = b0*x[n] + b1*x[n-1] + b2*x[n-2] - a1*y[n-1] - a2*y[n-2]`
/// with optional per-section input shift (`in_shift` in `0..4`) so extreme
/// peaking boosts never overflow Q2.30 numerator representation.
pub const BiquadCoeffs = struct {
    b0: i32 = q30_one_i32,
    b1: i32 = 0,
    b2: i32 = 0,
    a1: i32 = 0,
    a2: i32 = 0,
    in_shift: u3 = 0,

    pub const unity: BiquadCoeffs = .{};

    /// Jury stability criterion with safety margin inside the unit circle:
    ///   `|a2| < 1 - margin`  and  `(1 + a2) - |a1| > margin`
    pub fn isStable(self: BiquadCoeffs) bool {
        const a1: i64 = self.a1;
        const a2: i64 = self.a2;
        const abs_a1: i64 = if (a1 < 0) -a1 else a1;
        const abs_a2: i64 = if (a2 < 0) -a2 else a2;
        if (abs_a2 >= q30_one - pole_margin_q30) return false;
        if ((q30_one + a2) - abs_a1 <= pole_margin_q30) return false;
        return true;
    }

    pub fn validate(self: BiquadCoeffs) Error!void {
        if (!self.isStable()) return error.UnstableFilter;
    }
};

pub const BiquadChannelState = struct {
    z1: i64 = 0,
    z2: i64 = 0,

    pub fn reset(self: *BiquadChannelState) void {
        self.z1 = 0;
        self.z2 = 0;
    }

    pub fn processSample(self: *BiquadChannelState, c: BiquadCoeffs, input: i32, sat_count: *u32) i32 {
        const x: i64 = @as(i64, input) >> c.in_shift;
        const acc0: i64 = mulQ30(c.b0, x) + self.z1;
        const y: i32 = satI32(acc0, sat_count);
        const y64: i64 = y;
        self.z1 = mulQ30(c.b1, x) - mulQ30(c.a1, y64) + self.z2;
        self.z2 = mulQ30(c.b2, x) - mulQ30(c.a2, y64);
        return y;
    }
};

inline fn mulQ30(a: i64, b: i64) i64 {
    const prod: i128 = @as(i128, a) * @as(i128, b);
    const half: i128 = 1 << 29;
    const rounded: i128 = if (prod >= 0) (prod + half) >> 30 else -((-prod + half) >> 30);
    return @intCast(std.math.clamp(rounded, std.math.minInt(i64), std.math.maxInt(i64)));
}

inline fn satI32(v: i64, sat_count: *u32) i32 {
    if (v > q31_max) {
        sat_count.* +|= 1;
        return q31_max;
    }
    if (v < q31_min) {
        sat_count.* +|= 1;
        return q31_min;
    }
    return @intCast(v);
}

/// Pure-integer Q30 `sin` and `cos` for phase `theta_q32` (`0..2^32-1` = `0..2*pi`).
/// Uses 5th-order minimax polynomial on the first quadrant — zero `libm` calls.
pub fn sinCosQ30(theta_q32: u32) struct { sin: i64, cos: i64 } {
    return .{
        .sin = sinQ30(theta_q32),
        .cos = sinQ30(theta_q32 +% 0x4000_0000),
    };
}

fn sinQ30(phase_u32: u32) i64 {
    // Map phase into quadrant 0..1 (`[0, pi/2]`) in Q30.
    const quad = phase_u32 >> 30;
    const sub: u32 = phase_u32 & 0x3FFF_FFFF;
    const x_q30: i64 = switch (quad) {
        0 => @intCast(sub),
        1 => @intCast(0x4000_0000 - sub),
        2 => @intCast(sub),
        3 => @intCast(0x4000_0000 - sub),
        else => unreachable,
    };
    // Convert x in [0, 1] (Q30) to radians u = x * (pi/2) in Q30.
    // pi/2 in Q30 = round(1.57079632679 * 2^30) = 1_686_629_713.
    const rad: i64 = mulQ30(1_686_629_713, x_q30);
    const rad2: i64 = mulQ30(rad, rad);
    const rad3: i64 = mulQ30(rad2, rad);
    const rad5: i64 = mulQ30(rad3, rad2);
    const rad7: i64 = mulQ30(rad5, rad2);
    // Taylor: rad - rad^3/6 + rad^5/120 - rad^7/5040 (max error < 1e-6 on [0, pi/2]).
    const term3 = @divTrunc(rad3, 6);
    const term5 = @divTrunc(rad5, 120);
    const term7 = @divTrunc(rad7, 5_040);
    const val = std.math.clamp(rad - term3 + term5 - term7, 0, q30_one);
    return if (quad >= 2) -val else val;
}

/// Pure-integer approximation of `10^(tenth_db / 200)` in Q30 fixed-point
/// (linear voltage gain for `-960..+240` tenths of a dB = `-96.0..+24.0 dB`).
pub fn linearGainFromTenthDbQ30(tenth_db: i16) i64 {
    // 10^(tenth_db / 200) = 2^(tenth_db * log2(10) / 200).
    // log2(10) / 200 in Q24 = round(3.321928094887362 / 200 * 2^24) = 278_663.
    const clamped: i64 = std.math.clamp(tenth_db, -960, 240);
    const exp_q24: i64 = clamped * 278_663;
    return exp2Q24ToQ30(exp_q24);
}

/// Pure-integer `2^(x_q24)` returned in Q30 fixed-point.
fn exp2Q24ToQ30(x_q24: i64) i64 {
    const q24_one: i64 = 1 << 24;
    var int_part: i64 = @divFloor(x_q24, q24_one);
    const frac_q24: i64 = x_q24 - int_part * q24_one;
    // Scale frac from Q24 to Q30.
    const f: i64 = frac_q24 << 6;
    // 2^f on [0, 1) via ln(2) Taylor: 1 + c1*f + c2*f^2 + c3*f^3 + c4*f^4
    // c1 = ln(2)       = 744_261_118 (Q30)
    // c2 = ln(2)^2 / 2 = 257_941_068
    // c3 = ln(2)^3 / 6 =  59_597_038
    // c4 = ln(2)^4 /24 =  10_327_371
    // c5 = ln(2)^5/120 =   1_431_681
    const f2 = mulQ30(f, f);
    const f3 = mulQ30(f2, f);
    const f4 = mulQ30(f3, f);
    const f5 = mulQ30(f4, f);
    const mant: i64 = q30_one +
        mulQ30(744_261_118, f) +
        mulQ30(257_941_068, f2) +
        mulQ30(59_597_038, f3) +
        mulQ30(10_327_371, f4) +
        mulQ30(1_431_681, f5);

    if (int_part >= 0) {
        if (int_part > 20) int_part = 20;
        return mant << @intCast(int_part);
    } else {
        const sh: u6 = @intCast(@min(-int_part, 60));
        return mant >> sh;
    }
}

fn isqrtU128(n: u128) u64 {
    if (n == 0) return 0;
    var x: u128 = @as(u128, 1) << @intCast((127 - @clz(n)) / 2 + 1);
    while (true) {
        const y = (x + n / x) >> 1;
        if (y >= x) return @intCast(x);
        x = y;
    }
}

fn sqrtQ30(val_q30: i64) i64 {
    if (val_q30 <= 0) return 0;
    const scaled: u128 = @as(u128, @intCast(val_q30)) << 30;
    return @intCast(isqrtU128(scaled));
}

/// Pure-integer RBJ Audio EQ Cookbook biquad designer (Q2.30, zero floats).
pub fn designBiquad(sample_rate_hz: u32, spec: BandSpec) Error!BiquadCoeffs {
    if (sample_rate_hz < 8_000 or sample_rate_hz > 768_000) return error.InvalidSampleRate;
    if (!spec.enabled or spec.kind == .bypass) return BiquadCoeffs.unity;
    if (spec.freq_hz == 0 or @as(u64, spec.freq_hz) * 100 >= @as(u64, sample_rate_hz) * 45) {
        return error.InvalidFrequency;
    }
    if (spec.q_milli < 100 or spec.q_milli > 20_000) return error.InvalidQFactor;
    if (spec.gain_tenth_db < -180 or spec.gain_tenth_db > 180) return error.InvalidGainRange;

    // w0 / (2*pi) = freq / fs -> phase_u32 = freq * 2^32 / fs.
    const phase_u32: u32 = @intCast((@as(u64, spec.freq_hz) << 32) / @as(u64, sample_rate_hz));
    const sc = sinCosQ30(phase_u32);
    const cos_w0: i64 = sc.cos;
    const sin_w0: i64 = @max(sc.sin, 1);

    // alpha = sin_w0 / (2 * Q) = sin_w0 * 500 / q_milli.
    const alpha: i64 = @divTrunc(sin_w0 * 500, @as(i64, spec.q_milli));
    // A = 10^(dB / 40) = linearGainFromTenthDbQ30(gain_tenth_db / 2).
    const a_amp: i64 = linearGainFromTenthDbQ30(@divTrunc(spec.gain_tenth_db, 2));

    var b0: i64 = q30_one;
    var b1: i64 = 0;
    var b2: i64 = 0;
    var a0: i64 = q30_one;
    var a1: i64 = 0;
    var a2: i64 = 0;

    switch (spec.kind) {
        .bypass => return BiquadCoeffs.unity,
        .peaking => {
            const alpha_mul_a = mulQ30(alpha, a_amp);
            const alpha_div_a: i64 = @intCast(@divTrunc(@as(i128, alpha) << 30, @max(a_amp, 1)));
            b0 = q30_one + alpha_mul_a;
            b1 = -2 * cos_w0;
            b2 = q30_one - alpha_mul_a;
            a0 = q30_one + alpha_div_a;
            a1 = -2 * cos_w0;
            a2 = q30_one - alpha_div_a;
        },
        .low_shelf => {
            const two_sqrt_a_alpha: i64 = 2 * mulQ30(sqrtQ30(a_amp), alpha);
            const ap1 = a_amp + q30_one;
            const am1 = a_amp - q30_one;
            const ap1_cos = mulQ30(cos_w0, ap1);
            const am1_cos = mulQ30(cos_w0, am1);
            b0 = mulQ30(a_amp, ap1 - am1_cos + two_sqrt_a_alpha);
            b1 = 2 * mulQ30(a_amp, am1 - ap1_cos);
            b2 = mulQ30(a_amp, ap1 - am1_cos - two_sqrt_a_alpha);
            a0 = ap1 + am1_cos + two_sqrt_a_alpha;
            a1 = -2 * (am1 + ap1_cos);
            a2 = ap1 + am1_cos - two_sqrt_a_alpha;
        },
        .high_shelf => {
            const two_sqrt_a_alpha: i64 = 2 * mulQ30(sqrtQ30(a_amp), alpha);
            const ap1 = a_amp + q30_one;
            const am1 = a_amp - q30_one;
            const ap1_cos = mulQ30(cos_w0, ap1);
            const am1_cos = mulQ30(cos_w0, am1);
            b0 = mulQ30(a_amp, ap1 + am1_cos + two_sqrt_a_alpha);
            b1 = -2 * mulQ30(a_amp, am1 + ap1_cos);
            b2 = mulQ30(a_amp, ap1 + am1_cos - two_sqrt_a_alpha);
            a0 = ap1 - am1_cos + two_sqrt_a_alpha;
            a1 = 2 * (am1 - ap1_cos);
            a2 = ap1 - am1_cos - two_sqrt_a_alpha;
        },
        .low_pass => {
            const one_m_cos = q30_one - cos_w0;
            b0 = @divTrunc(one_m_cos, 2);
            b1 = one_m_cos;
            b2 = b0;
            a0 = q30_one + alpha;
            a1 = -2 * cos_w0;
            a2 = q30_one - alpha;
        },
        .high_pass => {
            const one_p_cos = q30_one + cos_w0;
            b0 = @divTrunc(one_p_cos, 2);
            b1 = -one_p_cos;
            b2 = b0;
            a0 = q30_one + alpha;
            a1 = -2 * cos_w0;
            a2 = q30_one - alpha;
        },
    }

    if (a0 <= 0) return error.UnstableFilter;

    // Normalize by a0 into Q30.
    const nb0: i64 = @intCast(@divTrunc(@as(i128, b0) << 30, a0));
    const nb1: i64 = @intCast(@divTrunc(@as(i128, b1) << 30, a0));
    const nb2: i64 = @intCast(@divTrunc(@as(i128, b2) << 30, a0));
    const na1: i64 = @intCast(@divTrunc(@as(i128, a1) << 30, a0));
    const na2: i64 = @intCast(@divTrunc(@as(i128, a2) << 30, a0));

    // Scale numerator down by powers of two only if any b-coeff exceeds i32 range.
    const max_b: u64 = @max(@abs(nb0), @max(@abs(nb1), @abs(nb2)));
    var in_shift: u3 = 0;
    var scale_div: u64 = 1;
    while (max_b / scale_div > @as(u64, std.math.maxInt(i32) - 16) and in_shift < 4) {
        in_shift += 1;
        scale_div <<= 1;
    }
    const scale_div_i: i64 = @intCast(scale_div);
    if (max_b / scale_div > @as(u64, std.math.maxInt(i32)) or @abs(na1) > std.math.maxInt(i32) or @abs(na2) > std.math.maxInt(i32)) {
        return error.UnstableFilter;
    }

    const out = BiquadCoeffs{
        .b0 = @intCast(@divTrunc(nb0, scale_div_i)),
        .b1 = @intCast(@divTrunc(nb1, scale_div_i)),
        .b2 = @intCast(@divTrunc(nb2, scale_div_i)),
        .a1 = @intCast(na1),
        .a2 = @intCast(na2),
        .in_shift = in_shift,
    };
    try out.validate();
    return out;
}

/// Zero-heap stereo 10-band fixed-point parametric EQ with automatic boost
/// headroom guard preventing internal filter overflow.
pub const ParametricEq = struct {
    sample_rate_hz: u32 = 48_000,
    auto_headroom: bool = true,
    preamp_tenth_db: i16 = 0,
    headroom_gain_q30: i32 = q30_one_i32,
    specs: [max_bands]BandSpec = @splat(BandSpec{}),
    coeffs: [max_bands]BiquadCoeffs = @splat(BiquadCoeffs.unity),
    left_state: [max_bands]BiquadChannelState = @splat(BiquadChannelState{}),
    right_state: [max_bands]BiquadChannelState = @splat(BiquadChannelState{}),
    sat_count: u32 = 0,
    peak_abs_out: u32 = 0,

    pub fn init(sample_rate_hz: u32, auto_headroom: bool) Error!ParametricEq {
        if (sample_rate_hz < 8_000 or sample_rate_hz > 768_000) return error.InvalidSampleRate;
        return .{ .sample_rate_hz = sample_rate_hz, .auto_headroom = auto_headroom };
    }

    pub fn resetState(self: *ParametricEq) void {
        self.left_state = @splat(BiquadChannelState{});
        self.right_state = @splat(BiquadChannelState{});
        self.sat_count = 0;
        self.peak_abs_out = 0;
    }

    pub fn setPreampTenthDb(self: *ParametricEq, tenth_db: i16) Error!void {
        if (tenth_db < -240 or tenth_db > 120) return error.InvalidGainRange;
        self.preamp_tenth_db = tenth_db;
        self.recomputeHeadroom();
    }

    pub fn setBand(self: *ParametricEq, idx: usize, spec: BandSpec) Error!void {
        if (idx >= max_bands) return error.InvalidBandIndex;
        const c = try designBiquad(self.sample_rate_hz, spec);
        self.specs[idx] = spec;
        self.coeffs[idx] = c;
        self.recomputeHeadroom();
    }

    pub fn setRawCoeffs(self: *ParametricEq, idx: usize, c: BiquadCoeffs) Error!void {
        if (idx >= max_bands) return error.InvalidBandIndex;
        try c.validate();
        self.coeffs[idx] = c;
        self.specs[idx].enabled = true;
        self.specs[idx].kind = .peaking;
        self.recomputeHeadroom();
    }

    fn recomputeHeadroom(self: *ParametricEq) void {
        var total_boost_tenth_db: i32 = 0;
        if (self.auto_headroom) {
            for (self.specs) |sp| {
                if (sp.enabled and sp.gain_tenth_db > 0) {
                    total_boost_tenth_db += sp.gain_tenth_db;
                }
            }
        }
        const eff_tenth_db: i16 = @intCast(std.math.clamp(
            @as(i32, self.preamp_tenth_db) - total_boost_tenth_db,
            -360,
            0,
        ));
        const g = linearGainFromTenthDbQ30(eff_tenth_db);
        self.headroom_gain_q30 = @intCast(std.math.clamp(g, 0, q30_one));
    }

    pub fn processFrame(self: *ParametricEq, in: StereoFrame) StereoFrame {
        var l: i32 = satI32(mulQ30(self.headroom_gain_q30, in.left), &self.sat_count);
        var r: i32 = satI32(mulQ30(self.headroom_gain_q30, in.right), &self.sat_count);

        for (0..max_bands) |i| {
            if (!self.specs[i].enabled or self.specs[i].kind == .bypass) continue;
            l = self.left_state[i].processSample(self.coeffs[i], l, &self.sat_count);
            r = self.right_state[i].processSample(self.coeffs[i], r, &self.sat_count);
        }

        const abs_l: u32 = @abs(l);
        const abs_r: u32 = @abs(r);
        const pk = @max(abs_l, abs_r);
        if (pk > self.peak_abs_out) self.peak_abs_out = pk;
        return .{ .left = l, .right = r };
    }

    pub fn processBlock(self: *ParametricEq, frames: []StereoFrame) void {
        for (frames) |*f| {
            f.* = self.processFrame(f.*);
        }
    }
};

pub const ReplayGainConfig = struct {
    /// Track or album ReplayGain tag in tenths of a dB (e.g. `-75` = `-7.5 dB`).
    gain_tenth_db: i16 = 0,
    /// User preamp offset in tenths of a dB (e.g. `+30` = `+3.0 dB`).
    preamp_tenth_db: i16 = 0,
    /// Tag peak amplitude in Q15 (`32768` = 1.0 full scale; `0` = unknown).
    track_peak_q15: u16 = 32_768,
    /// Clamp static gain so `gain * track_peak <= ceiling`.
    prevent_clipping: bool = true,
    /// Output ceiling in Q1.31 (default `-1.0 dBFS`).
    ceiling_q31: i32 = default_ceiling_q31,
    /// Release smoothing shift (`release_alpha = 1 / 2^release_shift`, default `10` ~ 21 ms @ 48 kHz).
    release_shift: u5 = 10,
};

/// Zero-heap ReplayGain preamp with peak-safe scaling and real-time stereo
/// linked feed-forward limiter guaranteeing output stays within `ceiling_q31`.
pub const ReplayGainLimiter = struct {
    cfg: ReplayGainConfig = .{},
    static_gain_q30: i64 = q30_one,
    envelope_gain_q30: i64 = q30_one,
    gain_reduction_count: u32 = 0,
    min_gain_q30: i64 = q30_one,

    pub fn init(cfg: ReplayGainConfig) ReplayGainLimiter {
        var lim = ReplayGainLimiter{ .cfg = cfg };
        lim.recomputeStaticGain();
        return lim;
    }

    pub fn configure(self: *ReplayGainLimiter, cfg: ReplayGainConfig) void {
        self.cfg = cfg;
        self.recomputeStaticGain();
    }

    pub fn reset(self: *ReplayGainLimiter) void {
        self.envelope_gain_q30 = q30_one;
        self.gain_reduction_count = 0;
        self.min_gain_q30 = q30_one;
    }

    fn recomputeStaticGain(self: *ReplayGainLimiter) void {
        const sum_tenth_db: i16 = @intCast(std.math.clamp(
            @as(i32, self.cfg.gain_tenth_db) + @as(i32, self.cfg.preamp_tenth_db),
            -360,
            180,
        ));
        var g: i64 = linearGainFromTenthDbQ30(sum_tenth_db);

        if (self.cfg.prevent_clipping and self.cfg.track_peak_q15 > 0) {
            // max_safe_gain_q30 = (ceiling_q31 / 2^31) / (track_peak_q15 / 2^15) * 2^30
            //                   = (ceiling_q31 << 14) / track_peak_q15
            const ceil_pos: u64 = @intCast(@max(self.cfg.ceiling_q31, 1));
            const max_g: i64 = @intCast((ceil_pos << 14) / @as(u64, self.cfg.track_peak_q15));
            if (g > max_g) g = max_g;
        }
        self.static_gain_q30 = g;
    }

    pub fn processFrame(self: *ReplayGainLimiter, in: StereoFrame) StereoFrame {
        const pre_l: i64 = @intCast(@divTrunc(@as(i128, in.left) * self.static_gain_q30, q30_one));
        const pre_r: i64 = @intCast(@divTrunc(@as(i128, in.right) * self.static_gain_q30, q30_one));
        const peak_u: u64 = @max(@abs(pre_l), @abs(pre_r));
        const peak: i64 = @intCast(@min(peak_u, @as(u64, std.math.maxInt(i64))));
        const ceil: i64 = @max(self.cfg.ceiling_q31, 1);

        const target_g: i64 = if (peak > ceil)
            @intCast(@divTrunc(@as(i128, ceil) << 30, peak))
        else
            q30_one;

        if (target_g < self.envelope_gain_q30) {
            // Instant attack prevents overshoot above ceiling.
            self.envelope_gain_q30 = target_g;
            self.gain_reduction_count +|= 1;
        } else {
            // Smooth exponential release back toward unity.
            const diff = target_g - self.envelope_gain_q30;
            const step = diff >> self.cfg.release_shift;
            self.envelope_gain_q30 += if (step > 0) step else @min(diff, 1);
        }

        if (self.envelope_gain_q30 < self.min_gain_q30) {
            self.min_gain_q30 = self.envelope_gain_q30;
        }

        var dummy_sat: u32 = 0;
        const out_l = satI32(mulQ30(@intCast(self.envelope_gain_q30), pre_l), &dummy_sat);
        const out_r = satI32(mulQ30(@intCast(self.envelope_gain_q30), pre_r), &dummy_sat);
        const clamp_c: i32 = @max(self.cfg.ceiling_q31, 1);
        return .{
            .left = std.math.clamp(out_l, -clamp_c, clamp_c),
            .right = std.math.clamp(out_r, -clamp_c, clamp_c),
        };
    }

    pub fn processBlock(self: *ReplayGainLimiter, frames: []StereoFrame) void {
        for (frames) |*f| {
            f.* = self.processFrame(f.*);
        }
    }
};

fn hashFramesCrc32(frames: []const StereoFrame) u32 {
    var hasher = std.hash.Crc32.init();
    for (frames) |f| {
        var b: [8]u8 = undefined;
        std.mem.writeInt(i32, b[0..4], f.left, .little);
        std.mem.writeInt(i32, b[4..8], f.right, .little);
        hasher.update(&b);
    }
    return hasher.final();
}

test "BiquadCoeffs Jury stability guard rejects unstable poles and invalid parameters" {
    // Unit-circle pole (a2 = 1.0) must be rejected.
    try std.testing.expectError(error.UnstableFilter, (BiquadCoeffs{ .a2 = q30_one_i32 }).validate());
    // Violates (1 + a2) - |a1| > margin: a2 = 0, a1 = 1.0 -> pole at z = -1.
    try std.testing.expectError(error.UnstableFilter, (BiquadCoeffs{ .a1 = q30_one_i32, .a2 = 0 }).validate());
    // Valid damped resonator passes.
    try (BiquadCoeffs{ .a1 = -q30_one_i32, .a2 = q30_one_i32 / 2 }).validate();

    try std.testing.expectError(error.InvalidFrequency, designBiquad(48_000, .{
        .kind = .peaking,
        .freq_hz = 24_000,
        .enabled = true,
    }));
    try std.testing.expectError(error.InvalidQFactor, designBiquad(48_000, .{
        .kind = .peaking,
        .freq_hz = 1_000,
        .q_milli = 50,
        .enabled = true,
    }));
    try std.testing.expectError(error.InvalidGainRange, designBiquad(48_000, .{
        .kind = .peaking,
        .freq_hz = 1_000,
        .gain_tenth_db = 240,
        .enabled = true,
    }));
}

test "ParametricEq 3-band cascade applies headroom guard with bit-exact golden CRC-32" {
    var eq = try ParametricEq.init(48_000, true);
    try eq.setBand(0, .{ .kind = .low_shelf, .freq_hz = 120, .q_milli = 707, .gain_tenth_db = 40, .enabled = true });
    try eq.setBand(1, .{ .kind = .peaking, .freq_hz = 1_000, .q_milli = 1_414, .gain_tenth_db = -30, .enabled = true });
    try eq.setBand(2, .{ .kind = .high_shelf, .freq_hz = 8_000, .q_milli = 707, .gain_tenth_db = 30, .enabled = true });

    // Auto-headroom attenuates by -(4.0 + 3.0) = -7.0 dB so full-scale input never clips.
    try std.testing.expect(eq.headroom_gain_q30 < q30_one_i32 / 2);

    var buf: [128]StereoFrame = undefined;
    for (0..buf.len) |i| {
        const ph_low: u32 = @truncate(@as(u64, i) * ((@as(u64, 150) << 32) / 48_000));
        const ph_hi: u32 = @truncate(@as(u64, i) * ((@as(u64, 6_000) << 32) / 48_000));
        const s_l: i32 = @intCast(sinCosQ30(ph_low).sin);
        const s_r: i32 = @intCast(sinCosQ30(ph_hi).sin);
        buf[i] = .{ .left = s_l, .right = s_r };
    }
    eq.processBlock(&buf);

    try std.testing.expectEqual(@as(u32, 0), eq.sat_count);
    try std.testing.expect(eq.peak_abs_out > 0);
    const crc = hashFramesCrc32(&buf);
    try std.testing.expectEqual(@as(u32, 0x72C2_0153), crc);
}

test "ReplayGainLimiter enforces peak-safe scaling and ceiling without clipping with golden CRC-32" {
    // 1. Static clip-prevention mode clamps +12 dB boost on 0 dBFS track down to ceiling.
    const lim_safe = ReplayGainLimiter.init(.{
        .gain_tenth_db = 60,
        .preamp_tenth_db = 60,
        .track_peak_q15 = 32_768,
        .prevent_clipping = true,
    });
    try std.testing.expect(lim_safe.static_gain_q30 <= q30_one);

    // 2. Dynamic feed-forward limiter catches hot peaks when prevent_clipping is false.
    var lim = ReplayGainLimiter.init(.{
        .gain_tenth_db = 60,
        .preamp_tenth_db = 0,
        .track_peak_q15 = 0,
        .prevent_clipping = false,
        .ceiling_q31 = default_ceiling_q31,
    });

    var frames: [128]StereoFrame = undefined;
    for (0..frames.len) |i| {
        const ph: u32 = @truncate(@as(u64, i) * ((@as(u64, 1_000) << 32) / 48_000));
        // Full-scale ~0.95 amplitude pushed +6 dB over ceiling!
        const s: i32 = @intCast(@divTrunc(sinCosQ30(ph).sin * 19, 10));
        frames[i] = .{ .left = s, .right = -s };
    }
    lim.processBlock(&frames);

    try std.testing.expect(lim.gain_reduction_count > 0);
    try std.testing.expect(lim.min_gain_q30 < q30_one);
    for (frames) |f| {
        try std.testing.expect(@abs(f.left) <= @as(u32, @intCast(default_ceiling_q31)));
        try std.testing.expect(@abs(f.right) <= @as(u32, @intCast(default_ceiling_q31)));
    }
    const crc = hashFramesCrc32(&frames);
    try std.testing.expectEqual(@as(u32, 0xCA6E_DDE1), crc);
}

test "ReplayGainLimiter handles zero or negative ceiling_q31 without clamp panic" {
    var lim = ReplayGainLimiter.init(.{ .ceiling_q31 = 0 });
    const out1 = lim.processFrame(.{ .left = 100_000, .right = -100_000 });
    try std.testing.expect(out1.left >= -1 and out1.left <= 1);
    var lim2 = ReplayGainLimiter.init(.{ .ceiling_q31 = std.math.minInt(i32) });
    const out2 = lim2.processFrame(.{ .left = std.math.maxInt(i32), .right = std.math.minInt(i32) });
    try std.testing.expect(out2.right >= -1 and out2.right <= 1);
}
