//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Closed-loop AE + AWB convergence controller and 50/60 Hz anti-flicker guard
//! for `fw_drv_camera` (zero heap, pure integer Q8.8, freestanding-safe).
//!
//! Features:
//! - Bayer Gray-World + clipped-pixel rejection AWB estimator (`RGGB`/`BGGR`/`GBRG`/`GRBG`)
//! - Damped integer Q8.8 R/B gain controller with illuminant bounds and hysteresis
//! - Dynamic 50/60 Hz mains flicker detector + exposure quantization/promotion guard
//! - Joint AE+AWB convergence coordinator requiring N consecutive stable frames
//!   with a deterministic maximum-frame timeout

const std = @import("std");
const isp = @import("isp.zig");
const imx708 = @import("imx708.zig");
const exposure = @import("exposure.zig");

pub const Error = error{
    InvalidConfig,
    InvalidDimensions,
    BufferTooSmall,
    ZeroValidPixels,
};

/// Channel averages collected from a raw Bayer frame (excluding clipped/crushed pixels).
pub const BayerChannelStats = struct {
    mean_r: u16,
    mean_g: u16,
    mean_b: u16,
    valid_quads: u32,
    rejected_quads: u32,
};

/// Estimated illuminant family for telemetry/EXIF hints.
pub const IlluminantClass = enum(u8) {
    warm_tungsten,
    neutral_daylight,
    cool_shade,
};

/// AWB controller configuration.
pub const AwbConfig = struct {
    /// Minimum allowed R/B Q8.8 gain (`160` ~= 0.625x).
    min_gain_q8: u16 = 160,
    /// Maximum allowed R/B Q8.8 gain (`640` ~= 2.50x).
    max_gain_q8: u16 = 640,
    /// Step damping factor in Q8 (`96` ~= 0.375 per frame; prevents overshoot).
    damping_q8: u16 = 96,
    /// Convergence deadband in Q8 gain units (`6` ~= 2.3% change).
    converge_tol_q8: u16 = 6,
    /// Ignore Bayer quads where any channel is `<= black_floor` or `>= white_ceil`.
    black_floor: u8 = 12,
    white_ceil: u8 = 242,

    pub fn validate(self: AwbConfig) Error!void {
        if (self.min_gain_q8 == 0 or self.min_gain_q8 >= self.max_gain_q8) return error.InvalidConfig;
        if (self.damping_q8 == 0 or self.damping_q8 > 256) return error.InvalidConfig;
        if (self.black_floor >= self.white_ceil) return error.InvalidConfig;
    }
};

/// Compute unclipped R/G/B channel averages from a raw 8-bit Bayer buffer.
pub fn computeBayerChannelStats(
    bayer: []const u8,
    width: u16,
    height: u16,
    stride: usize,
    pattern: isp.BayerPattern,
    black_floor: u8,
    white_ceil: u8,
) Error!BayerChannelStats {
    if (width < 2 or height < 2 or (width & 1) != 0 or (height & 1) != 0) return error.InvalidDimensions;
    if (stride < width or bayer.len < (@as(usize, height) - 1) * stride + width) return error.BufferTooSmall;
    if (black_floor >= white_ceil) return error.InvalidConfig;

    var sum_r: u64 = 0;
    var sum_g: u64 = 0;
    var sum_b: u64 = 0;
    var valid: u32 = 0;
    var rejected: u32 = 0;

    var y: usize = 0;
    while (y < height) : (y += 2) {
        const row0 = bayer[y * stride ..];
        const row1 = bayer[(y + 1) * stride ..];
        var x: usize = 0;
        while (x < width) : (x += 2) {
            const p00 = row0[x];
            const p01 = row0[x + 1];
            const p10 = row1[x];
            const p11 = row1[x + 1];

            var r: u16 = 0;
            var g: u16 = 0;
            var b: u16 = 0;
            switch (pattern) {
                .rggb => {
                    r = p00;
                    g = (@as(u16, p01) + @as(u16, p10)) / 2;
                    b = p11;
                },
                .bggr => {
                    b = p00;
                    g = (@as(u16, p01) + @as(u16, p10)) / 2;
                    r = p11;
                },
                .gbrg => {
                    g = (@as(u16, p00) + @as(u16, p11)) / 2;
                    b = p01;
                    r = p10;
                },
                .grbg => {
                    g = (@as(u16, p00) + @as(u16, p11)) / 2;
                    r = p01;
                    b = p10;
                },
            }

            const min_c = @min(r, @min(g, b));
            const max_c = @max(r, @max(g, b));
            if (min_c <= black_floor or max_c >= white_ceil) {
                rejected += 1;
                continue;
            }
            sum_r += r;
            sum_g += g;
            sum_b += b;
            valid += 1;
        }
    }

    if (valid == 0) return error.ZeroValidPixels;
    return .{
        .mean_r = @intCast(sum_r / valid),
        .mean_g = @intCast(sum_g / valid),
        .mean_b = @intCast(sum_b / valid),
        .valid_quads = valid,
        .rejected_quads = rejected,
    };
}

/// Result of one AWB closed-loop step.
pub const AwbDecision = struct {
    gains: isp.WbGains,
    target_r_q8: u16,
    target_b_q8: u16,
    converged: bool,
    illuminant: IlluminantClass,
};

/// Closed-loop Gray-World AWB controller with Q8.8 damping and illuminant bounds.
pub const AwbController = struct {
    config: AwbConfig,
    gains: isp.WbGains = .{},
    locked: bool = false,

    pub fn init(cfg: AwbConfig) Error!AwbController {
        try cfg.validate();
        return .{ .config = cfg };
    }

    pub fn setLocked(self: *AwbController, locked: bool) void {
        self.locked = locked;
    }

    /// Update Q8.8 white-balance gains from Bayer channel averages.
    pub fn step(self: *AwbController, stats: BayerChannelStats) AwbDecision {
        const g_num: u32 = @as(u32, @max(@as(u16, 1), stats.mean_g)) << 8;
        const raw_r: u32 = g_num / @as(u32, @max(@as(u16, 1), stats.mean_r));
        const raw_b: u32 = g_num / @as(u32, @max(@as(u16, 1), stats.mean_b));

        const lo_gain = @min(self.config.min_gain_q8, self.config.max_gain_q8);
        const hi_gain = @max(self.config.min_gain_q8, self.config.max_gain_q8);
        const target_r: u16 = @intCast(std.math.clamp(raw_r, lo_gain, hi_gain));
        const target_b: u16 = @intCast(std.math.clamp(raw_b, lo_gain, hi_gain));

        if (!self.locked) {
            const err_r: i32 = @as(i32, target_r) - @as(i32, self.gains.r_q8);
            const err_b: i32 = @as(i32, target_b) - @as(i32, self.gains.b_q8);
            const step_r = dampedStep(err_r, self.config.damping_q8);
            const step_b = dampedStep(err_b, self.config.damping_q8);
            self.gains.r_q8 = @intCast(std.math.clamp(
                @as(i32, self.gains.r_q8) + step_r,
                @as(i32, lo_gain),
                @as(i32, hi_gain),
            ));
            self.gains.g_q8 = 256;
            self.gains.b_q8 = @intCast(std.math.clamp(
                @as(i32, self.gains.b_q8) + step_b,
                @as(i32, lo_gain),
                @as(i32, hi_gain),
            ));
        }

        const rem_r: u16 = @intCast(@abs(@as(i32, target_r) - @as(i32, self.gains.r_q8)));
        const rem_b: u16 = @intCast(@abs(@as(i32, target_b) - @as(i32, self.gains.b_q8)));
        const converged = (rem_r <= self.config.converge_tol_q8) and (rem_b <= self.config.converge_tol_q8);

        return .{
            .gains = self.gains,
            .target_r_q8 = target_r,
            .target_b_q8 = target_b,
            .converged = converged,
            .illuminant = classifyIlluminant(self.gains),
        };
    }
};

fn dampedStep(err: i32, damping_q8: u16) i32 {
    if (err == 0) return 0;
    const scaled = @divTrunc(err * @as(i32, damping_q8), 256);
    if (scaled != 0) return scaled;
    return if (err > 0) 1 else -1;
}

/// Classify illuminant from converged R/B Q8.8 white-balance gains.
pub fn classifyIlluminant(gains: isp.WbGains) IlluminantClass {
    // High B gain relative to R means scene was warm (red-heavy) tungsten light.
    if (gains.b_q8 > gains.r_q8 + 48) return .warm_tungsten;
    // High R gain relative to B means scene was cool (blue-heavy) shade/overcast.
    if (gains.r_q8 > gains.b_q8 + 48) return .cool_shade;
    return .neutral_daylight;
}

/// Flicker guard operating mode.
pub const FlickerMode = enum(u8) {
    off,
    force_50hz,
    force_60hz,
    auto_50_60,
};

/// Flicker guard configuration.
pub const FlickerConfig = struct {
    mode: FlickerMode = .auto_50_60,
    /// Regional fallback band when `.auto_50_60` detects flicker without distinguishing 50 vs 60 Hz.
    default_band: exposure.AntiBanding = .hz60,
    /// Minimum rolling-band contrast (permille of mean luma) indicating active mains flicker.
    detect_threshold_permille: u16 = 35,
    /// Consecutive oscillating frames needed to declare flicker active.
    detect_frames: u8 = 3,
    /// Consecutive quiet frames needed to clear detected flicker (hysteresis).
    clear_frames: u8 = 5,
};

/// Result of applying anti-flicker exposure & gain protection.
pub const GuardedExposure = struct {
    exposure_us: u32,
    ana_gain_milli: u32,
    dig_gain_q8: u16,
    active_band: exposure.AntiBanding,
    flicker_detected: bool,
    promoted_to_period: bool,
};

/// Dynamic 50/60 Hz mains flicker detector and exposure-snapping guard.
pub const FlickerGuard = struct {
    config: FlickerConfig = .{},
    active_band: exposure.AntiBanding = .off,
    flicker_detected: bool = false,
    osc_streak: u8 = 0,
    quiet_streak: u8 = 0,
    prev_luma_delta: i16 = 0,

    pub fn init(cfg: FlickerConfig) FlickerGuard {
        const initial_band: exposure.AntiBanding = switch (cfg.mode) {
            .off => .off,
            .force_50hz => .hz50,
            .force_60hz => .hz60,
            .auto_50_60 => cfg.default_band,
        };
        return .{
            .config = cfg,
            .active_band = initial_band,
        };
    }

    /// Feed per-frame luma delta and horizontal-band ripple metric (permille).
    /// `hint_band` may be `.hz50` or `.hz60` when row-FFT/band-period detection identifies mains freq.
    pub fn observeFrame(
        self: *FlickerGuard,
        luma_delta: i16,
        band_ripple_permille: u16,
        hint_band: exposure.AntiBanding,
    ) void {
        if (self.config.mode == .off) {
            self.active_band = .off;
            self.flicker_detected = false;
            return;
        }

        const sign_flip = (luma_delta > 0 and self.prev_luma_delta < 0) or
            (luma_delta < 0 and self.prev_luma_delta > 0);
        const oscillating = (band_ripple_permille >= self.config.detect_threshold_permille) or
            (sign_flip and @abs(luma_delta) >= 4);
        self.prev_luma_delta = luma_delta;

        if (oscillating) {
            self.osc_streak +|= 1;
            self.quiet_streak = 0;
            if (self.osc_streak >= self.config.detect_frames) {
                self.flicker_detected = true;
                if (self.config.mode == .auto_50_60) {
                    self.active_band = if (hint_band != .off) hint_band else self.config.default_band;
                }
            }
        } else {
            self.quiet_streak +|= 1;
            self.osc_streak = 0;
            if (self.quiet_streak >= self.config.clear_frames) {
                self.flicker_detected = false;
            }
        }

        switch (self.config.mode) {
            .force_50hz => self.active_band = .hz50,
            .force_60hz => self.active_band = .hz60,
            .off => self.active_band = .off,
            .auto_50_60 => {},
        }
    }

    /// Enforce mains anti-flicker quantization on `(exposure_us, ana_gain_milli, dig_gain_q8)`.
    /// Preserves total exposure product when promoting sub-period exposures up to 1 half-period.
    pub fn guardExposure(
        self: FlickerGuard,
        exp_us: u32,
        ana_milli: u32,
        dig_q8: u16,
        min_exp_us: u32,
        max_exp_us: u32,
    ) GuardedExposure {
        if (self.active_band == .off) {
            return .{
                .exposure_us = std.math.clamp(exp_us, min_exp_us, max_exp_us),
                .ana_gain_milli = ana_milli,
                .dig_gain_q8 = dig_q8,
                .active_band = .off,
                .flicker_detected = self.flicker_detected,
                .promoted_to_period = false,
            };
        }

        const period_us: u32 = switch (self.active_band) {
            .hz50 => 10_000,
            .hz60 => 8_333,
            .off => unreachable,
        };

        var out_exp = exp_us;
        var out_ana = ana_milli;
        var out_dig = dig_q8;
        var promoted = false;

        // If flicker is actively observed and exposure is shorter than one half-period,
        // promote exposure to 1x period when we have gain headroom to attenuate proportionally.
        if (self.flicker_detected and exp_us < period_us and period_us <= max_exp_us and exp_us > 0) {
            const total_prod: u64 = (@as(u64, exp_us) * @as(u64, ana_milli) * @as(u64, dig_q8)) >> 8;
            const min_prod_at_period: u64 = (@as(u64, period_us) * @as(u64, exposure.min_ana_gain_milli) * @as(u64, imx708.dig_gain_min_q8)) >> 8;
            if (total_prod >= min_prod_at_period) {
                out_exp = period_us;
                const max_ana = @max(exposure.min_ana_gain_milli, ana_milli);
                const max_dig = @max(imx708.dig_gain_min_q8, dig_q8);
                const req_ana: u64 = (total_prod + (period_us / 2)) / period_us;
                out_ana = @intCast(std.math.clamp(req_ana, exposure.min_ana_gain_milli, max_ana));
                const denom: u128 = @max(@as(u128, 1), @as(u128, out_exp) * @as(u128, out_ana));
                const req_dig: u128 = (@as(u128, total_prod) << 8) / denom;
                out_dig = @intCast(std.math.clamp(req_dig, imx708.dig_gain_min_q8, max_dig));
                promoted = true;
            }
        }

        if (!promoted) {
            out_exp = exposure.quantizeAntiBanding(out_exp, self.active_band, min_exp_us, max_exp_us);
        }

        return .{
            .exposure_us = out_exp,
            .ana_gain_milli = out_ana,
            .dig_gain_q8 = out_dig,
            .active_band = self.active_band,
            .flicker_detected = self.flicker_detected,
            .promoted_to_period = promoted,
        };
    }
};

/// Joint AE + AWB + anti-flicker convergence configuration.
pub const CoordinatorConfig = struct {
    ae: exposure.Config = .{},
    awb: AwbConfig = .{},
    flicker: FlickerConfig = .{},
    /// Consecutive frames where both AE and AWB are within deadband to declare converged.
    required_stable_frames: u8 = 3,
    /// Upper bound on convergence frames before timing out cleanly.
    max_converge_frames: u16 = 30,
};

/// Result of one joint AE + AWB + anti-flicker step.
pub const CoordinatorResult = struct {
    ae_decision: exposure.AeDecision,
    awb_decision: AwbDecision,
    guarded: GuardedExposure,
    stable_frames: u8,
    total_frames: u16,
    joint_converged: bool,
    timed_out: bool,
};

/// Lockstep coordinator driving `AeController`, `AwbController`, and `FlickerGuard`.
pub const AeAwbCoordinator = struct {
    ae: exposure.AeController,
    awb: AwbController,
    flicker: FlickerGuard,
    required_stable_frames: u8,
    max_converge_frames: u16,
    stable_frames: u8 = 0,
    total_frames: u16 = 0,
    prev_weighted_luma: u8 = 120,
    has_prev_luma: bool = false,

    pub fn init(cfg: CoordinatorConfig) (Error || exposure.Error)!AeAwbCoordinator {
        if (cfg.required_stable_frames == 0 or cfg.max_converge_frames == 0) {
            return error.InvalidConfig;
        }
        return .{
            .ae = try exposure.AeController.init(cfg.ae),
            .awb = try AwbController.init(cfg.awb),
            .flicker = FlickerGuard.init(cfg.flicker),
            .required_stable_frames = cfg.required_stable_frames,
            .max_converge_frames = cfg.max_converge_frames,
        };
    }

    pub fn resetConvergence(self: *AeAwbCoordinator) void {
        self.stable_frames = 0;
        self.total_frames = 0;
        self.has_prev_luma = false;
    }

    /// Execute one joint AE + AWB + anti-flicker iteration and return guarded sensor settings.
    pub fn step(
        self: *AeAwbCoordinator,
        metering: exposure.MeteringStats,
        bayer_stats: BayerChannelStats,
        band_ripple_permille: u16,
        hint_band: exposure.AntiBanding,
        geom: imx708.Mode.Geometry,
    ) CoordinatorResult {
        const luma_delta: i16 = if (self.has_prev_luma)
            @as(i16, metering.weighted_luma) - @as(i16, self.prev_weighted_luma)
        else
            0;
        self.prev_weighted_luma = metering.weighted_luma;
        self.has_prev_luma = true;

        self.flicker.observeFrame(luma_delta, band_ripple_permille, hint_band);
        self.ae.config.anti_banding = self.flicker.active_band;

        const ae_dec = self.ae.step(metering, geom);
        const awb_dec = self.awb.step(bayer_stats);

        const guarded = self.flicker.guardExposure(
            self.ae.exposure_us,
            self.ae.ana_gain_milli,
            self.ae.dig_gain_q8,
            self.ae.config.min_exposure_us,
            self.ae.config.max_exposure_us,
        );
        self.ae.exposure_us = guarded.exposure_us;
        self.ae.ana_gain_milli = guarded.ana_gain_milli;
        self.ae.dig_gain_q8 = guarded.dig_gain_q8;

        self.total_frames +|= 1;
        if (ae_dec.converged and awb_dec.converged) {
            self.stable_frames +|= 1;
        } else {
            self.stable_frames = 0;
        }

        const joint_converged = self.stable_frames >= self.required_stable_frames;
        const timed_out = !joint_converged and (self.total_frames >= self.max_converge_frames);

        return .{
            .ae_decision = ae_dec,
            .awb_decision = awb_dec,
            .guarded = guarded,
            .stable_frames = self.stable_frames,
            .total_frames = self.total_frames,
            .joint_converged = joint_converged,
            .timed_out = timed_out,
        };
    }
};

test "ae_awb_guard computeBayerChannelStats rejects clipped highlights and extracts RGGB means" {
    const w: u16 = 4;
    const h: u16 = 4;
    // 2x2 quads of RGGB: top-left quad clipped white (250), remaining 3 quads valid (R=160, G=120, B=80).
    var bayer = [_]u8{
        250, 250, 160, 120,
        250, 250, 120, 80,
        160, 120, 160, 120,
        120, 80,  120, 80,
    };
    const st = try computeBayerChannelStats(&bayer, w, h, w, .rggb, 12, 242);
    try std.testing.expectEqual(@as(u32, 3), st.valid_quads);
    try std.testing.expectEqual(@as(u32, 1), st.rejected_quads);
    try std.testing.expectEqual(@as(u16, 160), st.mean_r);
    try std.testing.expectEqual(@as(u16, 120), st.mean_g);
    try std.testing.expectEqual(@as(u16, 80), st.mean_b);
}

test "ae_awb_guard AwbController converges monotonically under tungsten light and classifies warm" {
    var awb = try AwbController.init(.{ .damping_q8 = 128, .converge_tol_q8 = 4 });
    // Warm tungsten: R=160, G=120, B=80 -> ideal r_q8 = 192, b_q8 = 384.
    const stats = BayerChannelStats{ .mean_r = 160, .mean_g = 120, .mean_b = 80, .valid_quads = 100, .rejected_quads = 0 };

    var last: AwbDecision = undefined;
    for (0..12) |_| {
        last = awb.step(stats);
    }
    try std.testing.expect(last.converged);
    try std.testing.expect(last.gains.r_q8 >= 188 and last.gains.r_q8 <= 196);
    try std.testing.expect(last.gains.b_q8 >= 380 and last.gains.b_q8 <= 388);
    try std.testing.expectEqual(IlluminantClass.warm_tungsten, last.illuminant);

    // Locked AWB holds gains fixed even when scene color shifts.
    awb.setLocked(true);
    const held = awb.step(.{ .mean_r = 70, .mean_g = 120, .mean_b = 180, .valid_quads = 100, .rejected_quads = 0 });
    try std.testing.expectEqual(last.gains.r_q8, held.gains.r_q8);
    try std.testing.expectEqual(last.gains.b_q8, held.gains.b_q8);
}

test "ae_awb_guard FlickerGuard detects 50Hz mains ripple and promotes sub-period exposure" {
    var fg = FlickerGuard.init(.{
        .mode = .auto_50_60,
        .default_band = .hz60,
        .detect_threshold_permille = 35,
        .detect_frames = 3,
        .clear_frames = 4,
    });

    // 3 frames with 50 Hz ripple -> switches active band to hz50 and sets flicker_detected.
    fg.observeFrame(8, 50, .hz50);
    fg.observeFrame(-9, 55, .hz50);
    fg.observeFrame(7, 48, .hz50);
    try std.testing.expect(fg.flicker_detected);
    try std.testing.expectEqual(exposure.AntiBanding.hz50, fg.active_band);

    // Sub-period exposure (5000 us) with high analog gain (4.0x = 4000 milli) promotes to 10_000 us @ ~2.0x gain!
    const g = fg.guardExposure(5_000, 4_000, 256, 100, 33_333);
    try std.testing.expect(g.promoted_to_period);
    try std.testing.expectEqual(@as(u32, 10_000), g.exposure_us);
    try std.testing.expect(g.ana_gain_milli >= 1_950 and g.ana_gain_milli <= 2_050);

    // 4 quiet frames clear flicker_detected via hysteresis.
    for (0..4) |_| fg.observeFrame(0, 5, .off);
    try std.testing.expect(!fg.flicker_detected);
}

test "ae_awb_guard AeAwbCoordinator reaches joint convergence after required stable frames" {
    var coord = try AeAwbCoordinator.init(.{
        .ae = .{ .target_luma = 120, .anti_banding = .hz60 },
        .awb = .{ .damping_q8 = 128, .converge_tol_q8 = 6 },
        .flicker = .{ .mode = .force_60hz },
        .required_stable_frames = 3,
        .max_converge_frames = 20,
    });
    const geom = imx708.Mode.binned_1536x864.geometry();

    var res: CoordinatorResult = undefined;
    for (0..15) |_| {
        res = coord.step(
            .{ .mean_luma = 120, .weighted_luma = 120 },
            .{ .mean_r = 110, .mean_g = 120, .mean_b = 135, .valid_quads = 64, .rejected_quads = 0 },
            0,
            .off,
            geom,
        );
        if (res.joint_converged) break;
    }
    try std.testing.expect(res.joint_converged);
    try std.testing.expect(!res.timed_out);
    try std.testing.expectEqual(@as(u8, 3), res.stable_frames);
    try std.testing.expectEqual(exposure.AntiBanding.hz60, res.guarded.active_band);
}

test "FlickerGuard handles low gain inputs under flicker promotion without clamp panic" {
    var fg = FlickerGuard.init(.{ .mode = .force_60hz });
    fg.flicker_detected = true;
    const dec = fg.guardExposure(4_000, 500, 100, 1_000, 33_333);
    try std.testing.expect(dec.exposure_us >= 1_000);
}
