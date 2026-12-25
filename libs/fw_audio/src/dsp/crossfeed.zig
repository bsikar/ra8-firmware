//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8FW-1690: Bauer stereophonic-to-binaural (BS2B) and Meier natural stereo
//! crossfeed DSP filter with configurable cutoff frequency, feed-level presets,
//! and optional interaural time delay (ITD).
//!
//! Complementary topology:
//!   C(z) = g_c * H_lp(z)        (crossfeed low-pass path)
//!   D(z) = 1 - C(z)             (direct complementary shelving path)
//!
//! In minimum-phase BS2B mode, `D(z) + C(z) == 1` identically at every
//! frequency, guaranteeing bit-flat 0.000 dB mono response and exact DC
//! separation equal to `feed_db`. Optional Meier ITD mode adds a bounded
//! zero-heap acoustic head-delay line to the crossfeed path.
//!
//! Pure freestanding Zig, zero heap allocation.

const std = @import("std");
const math = std.math;
const biquad = @import("biquad.zig");

pub const Error = error{
    InvalidSampleRate,
    InvalidCutoff,
    InvalidFeedLevel,
    InvalidItd,
};

pub const Topology = enum {
    /// Minimum-phase Bauer / BS2B complementary shelving + crossfeed.
    /// Exact 0 dB flat mono sum across the entire spectrum.
    bs2b_minimum_phase,
    /// Jan Meier natural crossfeed adding an acoustic interaural time delay
    /// (`itd_us`, typically 210..300 us) on the crossfeed path.
    meier_itd,
};

pub const Preset = enum {
    bypass,
    /// BS2B default (700 Hz cutoff, 4.5 dB feed separation).
    default,
    /// Chu Moy classic (700 Hz cutoff, 6.0 dB feed separation).
    cmoy,
    /// Jan Meier Corda minimum-phase (650 Hz cutoff, 9.5 dB feed separation).
    jmeier,
    /// Jan Meier acoustic ITD (700 Hz cutoff, 6.0 dB feed, 260 us ITD).
    meier_natural,
    /// Subtle near-field monitor crossfeed (750 Hz cutoff, 3.0 dB feed).
    subtle,
};

pub const CrossfeedConfig = struct {
    cutoff_hz: f64 = 700.0,
    /// Low-frequency L/R channel separation in dB (`1.0 .. 15.0 dB`).
    feed_db: f64 = 4.5,
    topology: Topology = .bs2b_minimum_phase,
    /// Interaural time delay in microseconds (used in `.meier_itd` mode, `0..500 us`).
    itd_us: f64 = 0.0,
    enabled: bool = true,

    pub fn fromPreset(preset: Preset) CrossfeedConfig {
        return switch (preset) {
            .bypass => .{ .cutoff_hz = 700.0, .feed_db = 4.5, .topology = .bs2b_minimum_phase, .itd_us = 0.0, .enabled = false },
            .default => .{ .cutoff_hz = 700.0, .feed_db = 4.5, .topology = .bs2b_minimum_phase, .itd_us = 0.0, .enabled = true },
            .cmoy => .{ .cutoff_hz = 700.0, .feed_db = 6.0, .topology = .bs2b_minimum_phase, .itd_us = 0.0, .enabled = true },
            .jmeier => .{ .cutoff_hz = 650.0, .feed_db = 9.5, .topology = .bs2b_minimum_phase, .itd_us = 0.0, .enabled = true },
            .meier_natural => .{ .cutoff_hz = 700.0, .feed_db = 6.0, .topology = .meier_itd, .itd_us = 260.0, .enabled = true },
            .subtle => .{ .cutoff_hz = 750.0, .feed_db = 3.0, .topology = .bs2b_minimum_phase, .itd_us = 0.0, .enabled = true },
        };
    }
};

/// Maximum ITD ring buffer samples (supports up to 500 us at 192 kHz = 96 samples).
pub const max_itd_samples: usize = 128;

/// 64-bit floating-point Bauer/Meier stereo crossfeed DSP filter.
pub const CrossfeedF64 = struct {
    sample_rate_hz: f64,
    cfg: CrossfeedConfig,
    /// One-pole low-pass pole coefficient `alpha = exp(-2*pi*fcut/fs)`.
    alpha: f64,
    /// Crossfeed DC gain `g_c = 1 / (1 + 10^(feed_db/20))`.
    g_cross: f64,
    lp_l: f64 = 0.0,
    lp_r: f64 = 0.0,
    delay_l: [max_itd_samples]f64 = @splat(0.0),
    delay_r: [max_itd_samples]f64 = @splat(0.0),
    delay_len: usize = 0,
    delay_pos: usize = 0,

    pub fn init(sample_rate_hz: f64, cfg: CrossfeedConfig) Error!CrossfeedF64 {
        if (!(sample_rate_hz > 0.0) or !math.isFinite(sample_rate_hz)) return error.InvalidSampleRate;
        if (!(cfg.cutoff_hz >= 100.0) or !(cfg.cutoff_hz <= 4000.0) or !(cfg.cutoff_hz < 0.45 * sample_rate_hz)) {
            return error.InvalidCutoff;
        }
        if (!(cfg.feed_db >= 1.0) or !(cfg.feed_db <= 15.0) or !math.isFinite(cfg.feed_db)) {
            return error.InvalidFeedLevel;
        }
        if (cfg.itd_us < 0.0 or cfg.itd_us > 500.0 or !math.isFinite(cfg.itd_us)) {
            return error.InvalidItd;
        }

        const alpha = @exp(-2.0 * math.pi * cfg.cutoff_hz / sample_rate_hz);
        const sep_ratio = math.pow(f64, 10.0, cfg.feed_db / 20.0);
        const g_cross = 1.0 / (1.0 + sep_ratio);

        var delay_len: usize = 0;
        if (cfg.topology == .meier_itd and cfg.itd_us > 0.0) {
            const max_f: f64 = @floatFromInt(max_itd_samples - 1);
            const raw_f = @round(cfg.itd_us * 1e-6 * sample_rate_hz);
            delay_len = if (!math.isFinite(raw_f) or raw_f >= max_f)
                max_itd_samples - 1
            else if (raw_f <= 0.0)
                0
            else
                @intFromFloat(raw_f);
        }

        return .{
            .sample_rate_hz = sample_rate_hz,
            .cfg = cfg,
            .alpha = alpha,
            .g_cross = g_cross,
            .delay_len = delay_len,
        };
    }

    pub fn initPreset(sample_rate_hz: f64, preset: Preset) Error!CrossfeedF64 {
        return init(sample_rate_hz, CrossfeedConfig.fromPreset(preset));
    }

    pub fn reset(self: *CrossfeedF64) void {
        self.lp_l = 0.0;
        self.lp_r = 0.0;
        @memset(&self.delay_l, 0.0);
        @memset(&self.delay_r, 0.0);
        self.delay_pos = 0;
    }

    pub inline fn processFrame(self: *CrossfeedF64, frame: [2]f64) [2]f64 {
        if (!self.cfg.enabled) return frame;

        const one_minus_alpha = 1.0 - self.alpha;
        self.lp_l = one_minus_alpha * frame[0] + self.alpha * self.lp_l;
        self.lp_r = one_minus_alpha * frame[1] + self.alpha * self.lp_r;

        const cross_l = self.g_cross * self.lp_l;
        const cross_r = self.g_cross * self.lp_r;
        const direct_l = frame[0] - cross_l;
        const direct_r = frame[1] - cross_r;

        if (self.delay_len == 0) {
            return .{ direct_l + cross_r, direct_r + cross_l };
        }

        const read_idx = (self.delay_pos + max_itd_samples - self.delay_len) % max_itd_samples;
        const delayed_l = self.delay_l[read_idx];
        const delayed_r = self.delay_r[read_idx];
        self.delay_l[self.delay_pos] = cross_l;
        self.delay_r[self.delay_pos] = cross_r;
        self.delay_pos = (self.delay_pos + 1) % max_itd_samples;

        return .{ direct_l + delayed_r, direct_r + delayed_l };
    }

    pub fn processFrames(self: *CrossfeedF64, frames: [][2]f64) void {
        for (frames) |*f| {
            f.* = self.processFrame(f.*);
        }
    }

    /// Analytic magnitude (dB) of the crossfeed path `C(e^{jw})` at `freq_hz`.
    pub fn crossPathDb(self: *const CrossfeedF64, freq_hz: f64) f64 {
        if (!self.cfg.enabled) return -200.0;
        const w = 2.0 * math.pi * freq_hz / self.sample_rate_hz;
        const num = self.g_cross * (1.0 - self.alpha);
        const den_re = 1.0 - self.alpha * @cos(w);
        const den_im = self.alpha * @sin(w);
        const mag = num / @sqrt(den_re * den_re + den_im * den_im);
        return 20.0 * @log10(@max(mag, 1e-20));
    }

    /// Analytic magnitude (dB) of the direct path `D(e^{jw}) = 1 - C(e^{jw})`.
    pub fn directPathDb(self: *const CrossfeedF64, freq_hz: f64) f64 {
        if (!self.cfg.enabled) return 0.0;
        const w = 2.0 * math.pi * freq_hz / self.sample_rate_hz;
        const num = self.g_cross * (1.0 - self.alpha);
        const den_re = 1.0 - self.alpha * @cos(w);
        const den_im = self.alpha * @sin(w);
        const den_sq = den_re * den_re + den_im * den_im;
        const c_re = num * den_re / den_sq;
        const c_im = -num * den_im / den_sq;
        const d_re = 1.0 - c_re;
        const d_im = -c_im;
        const mag = @sqrt(d_re * d_re + d_im * d_im);
        return 20.0 * @log10(@max(mag, 1e-20));
    }
};

/// Q31 fixed-point Bauer/Meier stereo crossfeed DSP filter.
pub const CrossfeedQ31 = struct {
    enabled: bool,
    alpha_q31: i32,
    one_minus_alpha_q31: i32,
    g_cross_q31: i32,
    lp_l: i32 = 0,
    lp_r: i32 = 0,
    delay_l: [max_itd_samples]i32 = @splat(0),
    delay_r: [max_itd_samples]i32 = @splat(0),
    delay_len: usize = 0,
    delay_pos: usize = 0,

    pub fn init(sample_rate_hz: f64, cfg: CrossfeedConfig) Error!CrossfeedQ31 {
        const f = try CrossfeedF64.init(sample_rate_hz, cfg);
        return .{
            .enabled = cfg.enabled,
            .alpha_q31 = biquad.f64ToQ31(f.alpha),
            .one_minus_alpha_q31 = biquad.f64ToQ31(1.0 - f.alpha),
            .g_cross_q31 = biquad.f64ToQ31(f.g_cross),
            .delay_len = f.delay_len,
        };
    }

    pub fn reset(self: *CrossfeedQ31) void {
        self.lp_l = 0;
        self.lp_r = 0;
        @memset(&self.delay_l, 0);
        @memset(&self.delay_r, 0);
        self.delay_pos = 0;
    }

    pub inline fn processFrame(self: *CrossfeedQ31, frame: [2]i32) [2]i32 {
        if (!self.enabled) return frame;

        const lp_l_acc = (@as(i64, self.one_minus_alpha_q31) * @as(i64, frame[0])) +|
            (@as(i64, self.alpha_q31) * @as(i64, self.lp_l));
        const lp_r_acc = (@as(i64, self.one_minus_alpha_q31) * @as(i64, frame[1])) +|
            (@as(i64, self.alpha_q31) * @as(i64, self.lp_r));
        self.lp_l = biquad.roundShiftSatQ31(lp_l_acc, 31);
        self.lp_r = biquad.roundShiftSatQ31(lp_r_acc, 31);

        const cross_l = biquad.roundShiftSatQ31(@as(i64, self.g_cross_q31) * @as(i64, self.lp_l), 31);
        const cross_r = biquad.roundShiftSatQ31(@as(i64, self.g_cross_q31) * @as(i64, self.lp_r), 31);
        const direct_l = frame[0] -| cross_l;
        const direct_r = frame[1] -| cross_r;

        if (self.delay_len == 0) {
            return .{ direct_l +| cross_r, direct_r +| cross_l };
        }

        const read_idx = (self.delay_pos + max_itd_samples - self.delay_len) % max_itd_samples;
        const delayed_l = self.delay_l[read_idx];
        const delayed_r = self.delay_r[read_idx];
        self.delay_l[self.delay_pos] = cross_l;
        self.delay_r[self.delay_pos] = cross_r;
        self.delay_pos = (self.delay_pos + 1) % max_itd_samples;
        return .{ direct_l +| delayed_r, direct_r +| delayed_l };
    }
};

test "BS2B crossfeed preserves bit-flat 0 dB mono response across all presets" {
    for ([_]Preset{ .default, .cmoy, .jmeier, .subtle }) |preset| {
        var cf = try CrossfeedF64.initPreset(48000.0, preset);
        var max_err: f64 = 0.0;
        for (0..512) |i| {
            const t = @as(f64, @floatFromInt(i)) / 48000.0;
            const mono = 0.4 * @sin(2.0 * math.pi * 120.0 * t) + 0.4 * @sin(2.0 * math.pi * 6000.0 * t);
            const out = cf.processFrame(.{ mono, mono });
            max_err = @max(max_err, @max(@abs(out[0] - mono), @abs(out[1] - mono)));
        }
        try std.testing.expect(max_err < 1e-14);
    }
}

test "BS2B crossfeed achieves exact DC feed_db separation and high-frequency isolation" {
    for ([_]struct { preset: Preset, expected_sep_db: f64 }{
        .{ .preset = .default, .expected_sep_db = 4.5 },
        .{ .preset = .cmoy, .expected_sep_db = 6.0 },
        .{ .preset = .jmeier, .expected_sep_db = 9.5 },
    }) |tc| {
        var cf = try CrossfeedF64.initPreset(48000.0, tc.preset);
        var last: [2]f64 = .{ 0.0, 0.0 };
        // Feed DC on left channel only until steady state.
        for (0..2048) |_| {
            last = cf.processFrame(.{ 1.0, 0.0 });
        }
        const sep_db = 20.0 * @log10(last[0] / last[1]);
        try std.testing.expectApproxEqAbs(tc.expected_sep_db, sep_db, 0.01);

        // At 15 kHz, crossfeed leakage should be attenuated >25 dB below direct.
        const hf_sep = cf.directPathDb(15000.0) - cf.crossPathDb(15000.0);
        try std.testing.expect(hf_sep > 25.0);
    }
}

test "Meier ITD crossfeed delays crossfeed impulse by exact interaural time delay" {
    var cf = try CrossfeedF64.initPreset(48000.0, .meier_natural);
    // 260 us at 48 kHz = 12.48 -> 12 samples delay.
    try std.testing.expectEqual(@as(usize, 12), cf.delay_len);

    var first_nonzero_r: ?usize = null;
    for (0..64) |i| {
        const x: f64 = if (i == 0) 1.0 else 0.0;
        const out = cf.processFrame(.{ x, 0.0 });
        if (first_nonzero_r == null and @abs(out[1]) > 1e-12) {
            first_nonzero_r = i;
        }
    }
    try std.testing.expectEqual(@as(?usize, 12), first_nonzero_r);
}

test "adversarial: CrossfeedF64 clamps huge sample_rate_hz ITD delay without intFromFloat trap" {
    const cf = try CrossfeedF64.init(1e30, .{
        .topology = .meier_itd,
        .cutoff_hz = 700.0,
        .feed_db = 4.5,
        .itd_us = 250.0,
    });
    try std.testing.expectEqual(max_itd_samples - 1, cf.delay_len);
}
