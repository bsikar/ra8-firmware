//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Closed-loop auto-exposure (AE) metering and control engine for Sony `IMX708`
//! with 50/60 Hz mains anti-banding, highlight-clip protection, and `TPS61052`
//! flash pre-fire exposure scaling.
//!
//! Freestanding Zig, zero-heap, zero runtime floating-point (`libm`) dependencies.

const std = @import("std");
const bus_mod = @import("bus.zig");
const imx708 = @import("imx708.zig");

/// Mains power-line anti-banding mode.
pub const AntiBanding = enum(u8) {
    off = 0,
    hz50 = 50,
    hz60 = 60,

    /// Flicker half-period in microseconds (`10_000 us` @ 50 Hz, `8_333 us` @ 60 Hz).
    pub fn periodUs(self: AntiBanding) u32 {
        return switch (self) {
            .off => 0,
            .hz50 => 10_000,
            .hz60 => 8_333,
        };
    }
};

/// Hardware bounds matching Sony `IMX708` (`src/imx708.zig`) and `TPS61052` (`500 mA` peak).
pub const min_ana_gain_milli: u32 = 1123;
pub const max_ana_gain_milli: u32 = 16_000;
pub const tps61052_max_flash_ma: u16 = 500;

/// Comptime EV scale multipliers in permille for `-9..+9` third-stops (`-3.0..+3.0 EV`).
/// Evaluated strictly at compile time so Cortex-M85 links zero `libm` helpers.
const ev_third_scale_permille: [19]u32 = blk: {
    var t: [19]u32 = undefined;
    for (0..19) |i| {
        const thirds: f64 = @as(f64, @floatFromInt(@as(i32, @intCast(i)) - 9)) / 3.0;
        t[i] = @intFromFloat(@round(@exp2(thirds) * 1000.0));
    }
    break :blk t;
};

/// Luminance metering statistics extracted from an 8-bit luma frame.
pub const MeteringStats = struct {
    mean_luma: u8 = 0,
    weighted_luma: u8 = 0,
    clipped_highlight_permille: u16 = 0,
    shadow_permille: u16 = 0,
    min_luma: u8 = 0,
    max_luma: u8 = 0,
};

/// Compute center-weighted metering stats over an 8-bit luminance frame (`width × height`).
/// Uses 3×3 zone weights (`1, 2, 1 / 2, 4, 2 / 1, 2, 1`).
pub fn computeMeteringStats(
    luma: []const u8,
    width: u16,
    height: u16,
    stride: usize,
    highlight_threshold: u8,
    shadow_threshold: u8,
) Error!MeteringStats {
    if (width == 0 or height == 0) return error.InvalidDimensions;
    if (stride < width or luma.len < (@as(usize, height) - 1) * stride + width) return error.SourceTooSmall;

    var sum_raw: u64 = 0;
    var sum_weighted: u64 = 0;
    var weight_total: u64 = 0;
    var clipped: u64 = 0;
    var shadows: u64 = 0;
    var min_v: u8 = 255;
    var max_v: u8 = 0;

    const total_px: u64 = @as(u64, width) * @as(u64, height);
    const x_t1: usize = width / 3;
    const x_t2: usize = (width * 2) / 3;
    const y_t1: usize = height / 3;
    const y_t2: usize = (height * 2) / 3;

    var y: usize = 0;
    while (y < height) : (y += 1) {
        const row = luma[y * stride ..][0..width];
        const y_center = (y >= y_t1 and y < y_t2);
        var x: usize = 0;
        while (x < width) : (x += 1) {
            const v = row[x];
            sum_raw += v;
            const x_center = (x >= x_t1 and x < x_t2);
            const w: u64 = if (x_center and y_center) 4 else if (x_center or y_center) 2 else 1;
            sum_weighted += @as(u64, v) * w;
            weight_total += w;

            if (v >= highlight_threshold) clipped += 1;
            if (v <= shadow_threshold) shadows += 1;
            if (v < min_v) min_v = v;
            if (v > max_v) max_v = v;
        }
    }

    return .{
        .mean_luma = @intCast(sum_raw / total_px),
        .weighted_luma = @intCast(sum_weighted / @max(@as(u64, 1), weight_total)),
        .clipped_highlight_permille = @intCast((clipped * 1000) / total_px),
        .shadow_permille = @intCast((shadows * 1000) / total_px),
        .min_luma = min_v,
        .max_luma = max_v,
    };
}

/// Snap an exposure time (us) to an integer multiple of the mains anti-banding period
/// whenever `exposure_us >= period_us` (below one period, short exposures pass through).
pub fn quantizeAntiBanding(exposure_us: u32, mode: AntiBanding, min_us: u32, max_us: u32) u32 {
    const clamped = std.math.clamp(exposure_us, min_us, max_us);
    const period = mode.periodUs();
    if (period == 0 or clamped < period) return clamped;

    const multiples = clamped / period;
    const snapped_down = multiples * period;
    const snapped_up = (multiples + 1) * period;
    // Choose nearest multiple inside [min_us, max_us].
    const best = if (snapped_up <= max_us and (snapped_up - clamped) < (clamped - snapped_down))
        snapped_up
    else
        snapped_down;
    return std.math.clamp(best, min_us, max_us);
}

/// AE controller configuration.
pub const Config = struct {
    /// Target 8-bit scene luminance (`118` ~= 18% middle gray in sRGB).
    target_luma: u8 = 118,
    /// Deadband around effective target luminance for convergence stability.
    tolerance_luma: u8 = 6,
    /// Exposure compensation in 1/3 EV stops (`-9..+9` = `-3.0..+3.0 EV`).
    ev_bias_thirds: i8 = 0,
    /// Damping factor in permille (`600` = move 60% toward ideal exposure per frame).
    damping_permille: u16 = 600,
    /// Mains anti-banding mode (`hz50`, `hz60`, `off`).
    anti_banding: AntiBanding = .hz60,
    min_exposure_us: u32 = 100,
    max_exposure_us: u32 = 33_333,
    min_ana_gain_milli: u32 = min_ana_gain_milli,
    max_ana_gain_milli: u32 = max_ana_gain_milli,
    max_dig_gain_q8: u16 = 0x0400, // 4.0x digital gain ceiling
    /// Maximum tolerated clipped highlights (permille); exceeding triggers highlight pull-back.
    highlight_clip_limit_permille: u16 = 50,
    /// Luminance threshold below which AE flags `needs_flash = true` when at max exposure/gain.
    flash_trigger_luma: u8 = 45,
};

/// Single closed-loop AE controller step output.
pub const AeDecision = struct {
    exposure_us: u32,
    ana_gain_milli: u32,
    dig_gain_q8: u16,
    update: imx708.AeUpdate,
    converged: bool,
    highlight_clamped: bool,
    needs_flash: bool,
};

/// Flash pre-fire exposure scaling result for `TPS61052` capture.
pub const FlashCapturePlan = struct {
    capture_exposure_us: u32,
    capture_ana_gain_milli: u32,
    capture_dig_gain_q8: u16,
    effective_flash_ma: u16,
    flash_contribution_luma: u8,
    update: imx708.AeUpdate,
};

/// Errors produced by `exposure`.
pub const Error = error{
    InvalidConfig,
    InvalidDimensions,
    SourceTooSmall,
} || imx708.Error;

/// Closed-loop auto-exposure controller for Sony `IMX708`.
pub const AeController = struct {
    config: Config = .{},
    exposure_us: u32 = 8_333,
    ana_gain_milli: u32 = min_ana_gain_milli,
    dig_gain_q8: u16 = imx708.dig_gain_min_q8,
    settled_frames: u16 = 0,

    pub fn init(cfg: Config) Error!AeController {
        if (cfg.min_exposure_us == 0 or cfg.min_exposure_us > cfg.max_exposure_us) return error.InvalidConfig;
        if (cfg.min_ana_gain_milli < min_ana_gain_milli or cfg.min_ana_gain_milli > cfg.max_ana_gain_milli) {
            return error.InvalidConfig;
        }
        if (cfg.max_ana_gain_milli > max_ana_gain_milli) return error.InvalidConfig;
        if (cfg.ev_bias_thirds < -9 or cfg.ev_bias_thirds > 9) return error.InvalidConfig;
        if (cfg.damping_permille == 0 or cfg.damping_permille > 1000) return error.InvalidConfig;
        if (cfg.target_luma == 0) return error.InvalidConfig;

        const init_exp = quantizeAntiBanding(
            @min(cfg.max_exposure_us, @max(cfg.min_exposure_us, 8_333)),
            cfg.anti_banding,
            cfg.min_exposure_us,
            cfg.max_exposure_us,
        );
        return .{
            .config = cfg,
            .exposure_us = init_exp,
            .ana_gain_milli = cfg.min_ana_gain_milli,
            .dig_gain_q8 = imx708.dig_gain_min_q8,
        };
    }

    /// Compute the effective target luminance shifted by `ev_bias_thirds`.
    pub fn effectiveTargetLuma(self: *const AeController) u8 {
        const bias: i32 = std.math.clamp(@as(i32, self.config.ev_bias_thirds), -9, 9);
        const idx: usize = @intCast(bias + 9);
        const scaled: u32 = (@as(u32, self.config.target_luma) * ev_third_scale_permille[idx] + 500) / 1000;
        return @intCast(std.math.clamp(scaled, 16, 235));
    }

    /// Run one closed-loop AE iteration given current metering stats and `IMX708` mode geometry.
    pub fn step(self: *AeController, stats: MeteringStats, geom: imx708.Mode.Geometry) AeDecision {
        const target: i32 = self.effectiveTargetLuma();
        const measured: i32 = @max(@as(i32, 1), stats.weighted_luma);
        const highlight_clamped = stats.clipped_highlight_permille > self.config.highlight_clip_limit_permille;

        // Current total exposure product in (us * gain_milli * dig_q8 / 256).
        const cur_total: u64 = self.totalExposureProduct();

        var desired_ratio_q10: u64 = 1024;
        var converged = false;

        if (highlight_clamped) {
            // Pull exposure down proportionally to highlight excess (at least -20%, up to -50%).
            const excess: u64 = stats.clipped_highlight_permille - self.config.highlight_clip_limit_permille;
            const reduction: u64 = @min(@as(u64, 512), 205 + (excess * 3));
            desired_ratio_q10 = 1024 - reduction;
            self.settled_frames = 0;
        } else if (@abs(measured - target) <= self.config.tolerance_luma) {
            converged = true;
            self.settled_frames +|= 1;
        } else {
            self.settled_frames = 0;
            const raw_ratio_q10: u64 = (@as(u64, @intCast(target)) * 1024) / @as(u64, @intCast(measured));
            // Bound single-frame step to [0.25x .. 4.0x] before damping.
            const bounded_q10: u64 = std.math.clamp(raw_ratio_q10, 256, 4096);
            // Exponential damping toward 1.0x (`1024`).
            const d: i64 = self.config.damping_permille;
            const delta: i64 = @as(i64, @intCast(bounded_q10)) - 1024;
            const damped: i64 = 1024 + @divTrunc(delta * d, 1000);
            desired_ratio_q10 = @intCast(std.math.clamp(damped, 256, 4096));
        }

        const target_total: u64 = @max(@as(u64, 1), (cur_total * desired_ratio_q10) >> 10);
        const split = self.splitExposureAndGain(target_total);
        self.exposure_us = split.exp_us;
        self.ana_gain_milli = split.ana_milli;
        self.dig_gain_q8 = split.dig_q8;

        const at_max_ceiling = (self.exposure_us >= self.config.max_exposure_us or
            (self.config.anti_banding != .off and self.exposure_us + self.config.anti_banding.periodUs() > self.config.max_exposure_us)) and
            self.ana_gain_milli >= self.config.max_ana_gain_milli;
        const needs_flash = !highlight_clamped and stats.weighted_luma < self.config.flash_trigger_luma and at_max_ceiling;

        const lines = exposureUsToLines(self.exposure_us, geom.line_time_ns);
        return .{
            .exposure_us = self.exposure_us,
            .ana_gain_milli = self.ana_gain_milli,
            .dig_gain_q8 = self.dig_gain_q8,
            .update = .{
                .exposure_lines = lines,
                .ana_gain_milli = self.ana_gain_milli,
                .dig_gain_q8 = self.dig_gain_q8,
            },
            .converged = converged,
            .highlight_clamped = highlight_clamped,
            .needs_flash = needs_flash,
        };
    }

    /// Run one closed-loop AE step and atomically program `Imx708` inside `GROUPED_PARAMETER_HOLD`.
    pub fn stepAndApply(self: *AeController, sensor: *imx708.Imx708, stats: MeteringStats) Error!AeDecision {
        const decision = self.step(stats, sensor.mode.geometry());
        try sensor.applyAeUpdate(decision.update);
        return decision;
    }

    /// Compute exposure & gain scaling for a `TPS61052` main-flash capture using
    /// ambient vs pre-flash metering (clamping main flash current to `500 mA` board cap).
    pub fn computeFlashCapturePlan(
        self: *const AeController,
        ambient: MeteringStats,
        preflash: MeteringStats,
        preflash_ma: u16,
        requested_main_flash_ma: u16,
        geom: imx708.Mode.Geometry,
    ) FlashCapturePlan {
        const eff_main_ma: u16 = @min(@max(requested_main_flash_ma, 150), tps61052_max_flash_ma);
        const eff_pre_ma: u32 = @max(@as(u32, preflash_ma), 1);

        const amb_luma: u32 = @max(@as(u32, ambient.weighted_luma), 1);
        const pre_delta: u32 = if (preflash.weighted_luma > ambient.weighted_luma)
            preflash.weighted_luma - ambient.weighted_luma
        else
            0;

        // Predict total scene brightness under main flash current assuming linear LED flux scaling.
        const predicted_main_flash_luma: u32 = (pre_delta * @as(u32, eff_main_ma)) / eff_pre_ma;
        const predicted_total_luma: u32 = @max(@as(u32, 1), amb_luma + predicted_main_flash_luma);
        const target: u32 = self.effectiveTargetLuma();

        const cur_total: u64 = self.totalExposureProduct();
        const scaled_total: u64 = (cur_total * @as(u64, target)) / @as(u64, predicted_total_luma);
        const split = self.splitExposureAndGain(@max(@as(u64, 1), scaled_total));
        const lines = exposureUsToLines(split.exp_us, geom.line_time_ns);

        return .{
            .capture_exposure_us = split.exp_us,
            .capture_ana_gain_milli = split.ana_milli,
            .capture_dig_gain_q8 = split.dig_q8,
            .effective_flash_ma = eff_main_ma,
            .flash_contribution_luma = @intCast(@min(pre_delta, 255)),
            .update = .{
                .exposure_lines = lines,
                .ana_gain_milli = split.ana_milli,
                .dig_gain_q8 = split.dig_q8,
            },
        };
    }

    fn totalExposureProduct(self: *const AeController) u64 {
        return (@as(u64, self.exposure_us) * @as(u64, self.ana_gain_milli) * @as(u64, self.dig_gain_q8)) >> 8;
    }

    const SplitResult = struct {
        exp_us: u32,
        ana_milli: u32,
        dig_q8: u16,
    };

    fn splitExposureAndGain(self: *const AeController, target_total: u64) SplitResult {
        const min_gain: u64 = @max(@as(u64, 1), self.config.min_ana_gain_milli);
        const max_gain: u64 = @max(min_gain, self.config.max_ana_gain_milli);
        const min_exp: u32 = @min(self.config.min_exposure_us, self.config.max_exposure_us);
        const max_exp: u32 = @max(self.config.min_exposure_us, self.config.max_exposure_us);
        const max_dig: u16 = @max(imx708.dig_gain_min_q8, self.config.max_dig_gain_q8);

        // Prefer longer shutter (lowest noise) up to max_exposure_us before raising analog gain.
        const ideal_exp_u64: u64 = target_total / min_gain;
        const raw_exp: u32 = @intCast(std.math.clamp(ideal_exp_u64, min_exp, max_exp));
        const exp_us = quantizeAntiBanding(raw_exp, self.config.anti_banding, min_exp, max_exp);

        // Residual gain goes to analog gain first.
        const ideal_ana_u64: u64 = target_total / @max(@as(u64, 1), exp_us);
        const ana_milli: u32 = @intCast(std.math.clamp(ideal_ana_u64, min_gain, max_gain));

        // Any remaining headroom goes to digital gain (clamped to max_dig_gain_q8).
        const denom: u128 = @max(@as(u128, 1), @as(u128, exp_us) * @as(u128, ana_milli));
        const ideal_dig_u128: u128 = (@as(u128, target_total) << 8) / denom;
        const dig_q8: u16 = @intCast(std.math.clamp(ideal_dig_u128, imx708.dig_gain_min_q8, max_dig));

        return .{
            .exp_us = exp_us,
            .ana_milli = ana_milli,
            .dig_q8 = dig_q8,
        };
    }
};

/// Convert exposure time in microseconds into `IMX708` coarse integration lines.
pub fn exposureUsToLines(exposure_us: u32, line_time_ns: u32) u16 {
    const raw: u64 = (@as(u64, exposure_us) * 1000) / @max(@as(u64, 1), line_time_ns);
    return @intCast(std.math.clamp(raw, 1, 65000));
}

test "exposure anti-banding snaps to 50 Hz and 60 Hz periods cleanly" {
    try std.testing.expectEqual(@as(u32, 10_000), quantizeAntiBanding(12_000, .hz50, 100, 33_333));
    try std.testing.expectEqual(@as(u32, 20_000), quantizeAntiBanding(18_500, .hz50, 100, 33_333));
    try std.testing.expectEqual(@as(u32, 8_333), quantizeAntiBanding(9_000, .hz60, 100, 33_333));
    try std.testing.expectEqual(@as(u32, 16_666), quantizeAntiBanding(15_000, .hz60, 100, 33_333));
    // Short exposures below one flicker half-period pass through unsnapped.
    try std.testing.expectEqual(@as(u32, 2_500), quantizeAntiBanding(2_500, .hz60, 100, 33_333));
}

test "exposure closed-loop AE converges, enforces highlight guard, and applies to Imx708" {
    var mock_i2c: bus_mod.MockI2cBus = .{};
    var pwr_en: bus_mod.MockGpioPin = .{};
    var pwup: bus_mod.MockGpioPin = .{};
    var clk: bus_mod.MockClock = .{};
    mock_i2c.setReg(imx708.i2c_addr, imx708.Reg.chip_id, 0x07);
    mock_i2c.setReg(imx708.i2c_addr, imx708.Reg.chip_id + 1, 0x08);

    var cam = imx708.Imx708.init(.{
        .i2c = mock_i2c.bus(),
        .clock = clk.clock(),
        .pwr_en = pwr_en.pin(),
        .pwup = pwup.pin(),
    });
    try cam.powerOn();
    try cam.configureMode(.binned_2304x1296);

    var ae = try AeController.init(.{ .anti_banding = .hz60, .target_luma = 120, .highlight_clip_limit_permille = 50 });

    // Dark scene (weighted_luma=30) increases exposure/gain and writes IMX708 atomically.
    const initial_prod = ae.totalExposureProduct();
    const d1 = try ae.stepAndApply(&cam, .{ .mean_luma = 30, .weighted_luma = 30 });
    try std.testing.expect(!d1.converged);
    try std.testing.expect(ae.totalExposureProduct() > initial_prod);
    try std.testing.expectEqual(d1.update.exposure_lines, cam.exposure_lines);

    // Highlight-clip guard pulls exposure DOWN even if mean luma is below target!
    const before_hl = ae.totalExposureProduct();
    const d2 = try ae.stepAndApply(&cam, .{
        .mean_luma = 90,
        .weighted_luma = 90,
        .clipped_highlight_permille = 150, // 15% clipped > 5% limit
    });
    try std.testing.expect(d2.highlight_clamped);
    try std.testing.expect(ae.totalExposureProduct() < before_hl);

    // Target match converges cleanly.
    const d3 = ae.step(.{ .mean_luma = 120, .weighted_luma = 120 }, cam.mode.geometry());
    try std.testing.expect(d3.converged);
}

test "exposure TPS61052 flash pre-fire scaling clamps 500 mA and reduces capture exposure" {
    var ae = try AeController.init(.{ .target_luma = 120, .anti_banding = .hz60 });
    // Drive AE to high dark-scene exposure/gain.
    const geom = imx708.Mode.binned_2304x1296.geometry();
    for (0..8) |_| {
        _ = ae.step(.{ .mean_luma = 20, .weighted_luma = 20 }, geom);
    }
    const dark_prod = ae.totalExposureProduct();

    // Ambient luma = 20; 100 mA pre-flash boosts scene to 70 (+50 luma).
    // Main flash request of 900 mA must clamp to 500 mA (+250 predicted luma) and scale capture down!
    const plan = ae.computeFlashCapturePlan(
        .{ .mean_luma = 20, .weighted_luma = 20 },
        .{ .mean_luma = 70, .weighted_luma = 70 },
        100,
        900,
        geom,
    );
    try std.testing.expectEqual(@as(u16, 500), plan.effective_flash_ma);
    try std.testing.expectEqual(@as(u8, 50), plan.flash_contribution_luma);
    const flash_prod: u64 = (@as(u64, plan.capture_exposure_us) * @as(u64, plan.capture_ana_gain_milli) * @as(u64, plan.capture_dig_gain_q8)) >> 8;
    try std.testing.expect(flash_prod < dark_prod);
}

test "exposure computeMeteringStats weights center zone higher than corners" {
    const w: u16 = 9;
    const h: u16 = 9;
    var img: [w * h]u8 = @splat(20);
    // Bright center 3x3 block (250) -> clipped highlights + weighted_luma > mean_luma.
    for (3..6) |y| {
        for (3..6) |x| img[y * w + x] = 250;
    }
    const st = try computeMeteringStats(&img, w, h, w, 245, 25);
    try std.testing.expect(st.weighted_luma > st.mean_luma);
    try std.testing.expect(st.clipped_highlight_permille >= 100);
    try std.testing.expectEqual(@as(u8, 20), st.min_luma);
    try std.testing.expectEqual(@as(u8, 250), st.max_luma);
}

test "AeController clamps out-of-range ev_bias_thirds and extreme target_total safely" {
    var ae = try AeController.init(.{});
    ae.config.ev_bias_thirds = -128;
    try std.testing.expect(ae.effectiveTargetLuma() >= 16);
    ae.config.ev_bias_thirds = 127;
    try std.testing.expect(ae.effectiveTargetLuma() <= 235);
    ae.config.min_ana_gain_milli = 0;
    const sp = ae.splitExposureAndGain(std.math.maxInt(u64));
    try std.testing.expect(sp.dig_q8 >= imx708.dig_gain_min_q8);
}
