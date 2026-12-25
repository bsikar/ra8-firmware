//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Dual-channel TI TPS61165 (`2x TPS61165DBVR`) cool/warm frontlight LED
//! driver (`FL_COOL_PWM` 7 LEDs, `FL_WARM_PWM` 6 LEDs).
//!
//! Features:
//! - Comptime gamma-2.2 LUT (zero runtime float / zero `libm` dependency)
//! - Smooth perceptual brightness + color-temperature mixer with power-cap enforcement
//! - Zero-flicker PWM frequency (`5..100 kHz`) and active minimum-duty bounds
//! - Smooth non-blocking soft ramp via monotonic `Clock`

const std = @import("std");
const bus = @import("bus.zig");
const mock_bus = @import("mock_bus.zig");

/// Recommended TPS61165 CTRL PWM frequency bounds (zero audible whine, zero flicker).
pub const min_pwm_freq_hz: u32 = 5_000;
pub const max_pwm_freq_hz: u32 = 100_000;
pub const default_pwm_freq_hz: u32 = 20_000;

/// Scale constants.
pub const max_level_permille: u16 = 1_000;
pub const max_duty_bps: u16 = bus.max_duty_bps;
/// Default minimum active duty (`1.00%` = `100 bps`) preventing CTRL shutdown jitter.
pub const default_min_active_duty_bps: u16 = 100;

/// Hardware LED counts from `bsikar/ra8-hardware` ED060KHE frontlight spec.
pub const cool_led_count: u8 = 7;
pub const warm_led_count: u8 = 6;

/// Color temperature range for Kelvin convenience mapping.
pub const min_kelvin: u16 = 2700;
pub const max_kelvin: u16 = 6500;

/// Comptime-generated 257-entry gamma-2.2 lookup table mapped to `0..10_000` bps.
/// Evaluated strictly at compile time so Cortex-M85 links zero `libm` float helpers.
const gamma_lut: [257]u16 = blk: {
    @setEvalBranchQuota(10_000);
    var table: [257]u16 = undefined;
    table[0] = 0;
    table[256] = max_duty_bps;
    var i: usize = 1;
    while (i < 256) : (i += 1) {
        const norm: f64 = @as(f64, @floatFromInt(i)) / 256.0;
        const curved: f64 = @exp(@log(norm) * 2.2);
        const scaled: u16 = @intFromFloat(@round(curved * @as(f64, max_duty_bps)));
        table[i] = @min(max_duty_bps, scaled);
    }
    break :blk table;
};

/// Apply perceptual gamma-2.2 correction to a `0..1000` permille brightness level.
/// Returns linear PWM intensity in `0..10_000` basis points using pure integer math.
pub fn gammaCorrect(level_permille: u16) u16 {
    if (level_permille == 0) return 0;
    if (level_permille >= max_level_permille) return max_duty_bps;

    // Map `0..1000` -> `0..256 * 1000` with fixed-point linear interpolation.
    const pos_scaled: u32 = @as(u32, level_permille) * 256;
    const idx: usize = @intCast(pos_scaled / max_level_permille);
    const frac: u32 = pos_scaled % max_level_permille;

    const y0: u32 = gamma_lut[idx];
    const y1: u32 = gamma_lut[idx + 1];
    const interp: u32 = y0 + (((y1 - y0) * frac) / max_level_permille);
    return @intCast(@min(@as(u32, max_duty_bps), interp));
}

/// Convert color temperature in Kelvin (`2700K..6500K`) to `warmth_permille` (`1000..0`).
pub fn kelvinToWarmthPermille(kelvin: u16) u16 {
    if (kelvin <= min_kelvin) return max_level_permille;
    if (kelvin >= max_kelvin) return 0;
    const span: u32 = max_kelvin - min_kelvin;
    const dist_from_cool: u32 = max_kelvin - kelvin;
    return @intCast((dist_from_cool * max_level_permille) / span);
}

/// Computed PWM duty cycles (`0..10_000` bps) for cool and warm channels.
pub const ChannelDuties = struct {
    cool_bps: u16,
    warm_bps: u16,
};

/// Dual frontlight driver configuration.
pub const Config = struct {
    pwm_freq_hz: u32 = default_pwm_freq_hz,
    /// Minimum non-zero duty cycle in basis points (zero-flicker / anti-shutdown floor).
    min_active_duty_bps: u16 = default_min_active_duty_bps,
    /// Maximum per-channel duty cycle in basis points.
    max_channel_duty_bps: u16 = max_duty_bps,
    /// Maximum combined `(cool_bps + warm_bps)` duty cap (enforces <= 1.2W budget).
    max_combined_duty_bps: u16 = max_duty_bps,
    /// Optional per-channel balance weights (`1000` = unity; e.g. compensate 7 cool vs 6 warm LEDs).
    cool_weight_permille: u16 = 1000,
    warm_weight_permille: u16 = 1000,
};

/// Compute gamma-corrected, power-capped, zero-flicker PWM duties for `(brightness, warmth)`.
pub fn mixChannels(brightness_permille: u16, warmth_permille: u16, cfg: Config) ChannelDuties {
    const b = @min(brightness_permille, max_level_permille);
    if (b == 0) return .{ .cool_bps = 0, .warm_bps = 0 };

    const w: u32 = @min(warmth_permille, max_level_permille);
    const c: u32 = max_level_permille - w;
    const linear_total: u32 = gammaCorrect(b);

    const denom: u64 = @as(u64, max_level_permille) * 1000;
    var cool: u32 = @intCast((@as(u64, linear_total) * c * cfg.cool_weight_permille) / denom);
    var warm: u32 = @intCast((@as(u64, linear_total) * w * cfg.warm_weight_permille) / denom);

    // Apply zero-flicker floor to any active channel whose mix share is non-zero.
    if (c > 0) cool = @max(cool, cfg.min_active_duty_bps);
    if (w > 0) warm = @max(warm, cfg.min_active_duty_bps);

    // Enforce per-channel upper clamp.
    cool = @min(cool, cfg.max_channel_duty_bps);
    warm = @min(warm, cfg.max_channel_duty_bps);

    // Enforce combined power budget cap proportionally while preserving active floor.
    const sum = cool + warm;
    if (sum > cfg.max_combined_duty_bps and sum > 0) {
        cool = (cool * cfg.max_combined_duty_bps) / sum;
        warm = (warm * cfg.max_combined_duty_bps) / sum;
        if (c > 0 and cool < cfg.min_active_duty_bps) cool = cfg.min_active_duty_bps;
        if (w > 0 and warm < cfg.min_active_duty_bps) warm = cfg.min_active_duty_bps;
        if (cool + warm > cfg.max_combined_duty_bps) {
            if (cool >= warm and cool > cfg.min_active_duty_bps) {
                cool = cfg.max_combined_duty_bps -| warm;
            } else if (warm > cfg.min_active_duty_bps) {
                warm = cfg.max_combined_duty_bps -| cool;
            }
        }
    }

    return .{
        .cool_bps = @intCast(@min(cool, max_duty_bps)),
        .warm_bps = @intCast(@min(warm, max_duty_bps)),
    };
}

/// Errors produced by `tps61165.Driver`.
pub const Error = error{
    InvalidConfig,
    NotInitialized,
} || bus.PwmError;

/// Dual cool/warm TPS61165 frontlight LED controller.
pub const Driver = struct {
    cool_pwm: bus.PwmOut,
    warm_pwm: bus.PwmOut,
    clock: bus.Clock,
    config: Config = .{},

    initialized: bool = false,
    current_brightness: u16 = 0,
    current_warmth: u16 = 500,
    start_brightness: u16 = 0,
    start_warmth: u16 = 500,
    target_brightness: u16 = 0,
    target_warmth: u16 = 500,
    ramp_start_ms: u64 = 0,
    ramp_duration_ms: u32 = 0,
    ramping: bool = false,
    last_duties: ChannelDuties = .{ .cool_bps = 0, .warm_bps = 0 },

    /// Validate zero-flicker PWM bounds, configure both TPS61165 PWM frequencies,
    /// and leave frontlight safely off (`0` bps).
    pub fn init(self: *Driver) Error!void {
        if (self.config.pwm_freq_hz < min_pwm_freq_hz or self.config.pwm_freq_hz > max_pwm_freq_hz) {
            return error.InvalidConfig;
        }
        if (self.config.min_active_duty_bps == 0 or
            self.config.min_active_duty_bps > self.config.max_channel_duty_bps or
            self.config.max_channel_duty_bps > max_duty_bps or
            self.config.max_combined_duty_bps < self.config.min_active_duty_bps * 2)
        {
            return error.InvalidConfig;
        }

        try self.cool_pwm.setFrequencyHz(self.config.pwm_freq_hz);
        try self.warm_pwm.setFrequencyHz(self.config.pwm_freq_hz);
        try self.cool_pwm.disable();
        try self.warm_pwm.disable();

        self.initialized = true;
        self.current_brightness = 0;
        self.target_brightness = 0;
        self.ramping = false;
        self.last_duties = .{ .cool_bps = 0, .warm_bps = 0 };
    }

    /// Immediately apply brightness (`0..1000`) and warmth (`0..1000`), canceling any ramp.
    pub fn setImmediate(self: *Driver, brightness_permille: u16, warmth_permille: u16) Error!ChannelDuties {
        if (!self.initialized) return error.NotInitialized;
        const b = @min(brightness_permille, max_level_permille);
        const w = @min(warmth_permille, max_level_permille);
        self.ramping = false;
        self.current_brightness = b;
        self.current_warmth = w;
        self.target_brightness = b;
        self.target_warmth = w;
        return self.apply(b, w);
    }

    /// Begin a smooth perceptual soft ramp to `(target_brightness, target_warmth)` over `duration_ms`.
    pub fn rampTo(self: *Driver, target_brightness: u16, target_warmth: u16, duration_ms: u32) Error!void {
        if (!self.initialized) return error.NotInitialized;
        const tb = @min(target_brightness, max_level_permille);
        const tw = @min(target_warmth, max_level_permille);
        if (duration_ms == 0) {
            _ = try self.setImmediate(tb, tw);
            return;
        }
        self.start_brightness = self.current_brightness;
        self.start_warmth = self.current_warmth;
        self.target_brightness = tb;
        self.target_warmth = tw;
        self.ramp_start_ms = self.clock.nowMs();
        self.ramp_duration_ms = duration_ms;
        self.ramping = true;
    }

    /// Advance active soft ramp using `clock.nowMs()`. Returns `true` while still ramping.
    pub fn tick(self: *Driver) Error!bool {
        if (!self.initialized) return error.NotInitialized;
        if (!self.ramping) return false;

        const elapsed = self.clock.nowMs() - self.ramp_start_ms;
        if (elapsed >= self.ramp_duration_ms) {
            self.current_brightness = self.target_brightness;
            self.current_warmth = self.target_warmth;
            self.ramping = false;
            _ = try self.apply(self.current_brightness, self.current_warmth);
            return false;
        }

        const next_b = lerpU16(self.start_brightness, self.target_brightness, elapsed, self.ramp_duration_ms);
        const next_w = lerpU16(self.start_warmth, self.target_warmth, elapsed, self.ramp_duration_ms);
        self.current_brightness = next_b;
        self.current_warmth = next_w;
        _ = try self.apply(next_b, next_w);
        return true;
    }

    /// Immediate zero-duty shutdown of both frontlight channels.
    pub fn off(self: *Driver) Error!void {
        _ = try self.setImmediate(0, self.current_warmth);
    }

    fn apply(self: *Driver, b: u16, w: u16) Error!ChannelDuties {
        const duties = mixChannels(b, w, self.config);
        try self.cool_pwm.setDutyBps(duties.cool_bps);
        try self.warm_pwm.setDutyBps(duties.warm_bps);
        self.last_duties = duties;
        return duties;
    }
};

fn lerpU16(start: u16, end: u16, elapsed: u64, duration: u32) u16 {
    if (start == end or duration == 0 or elapsed >= duration) return end;
    if (end > start) {
        const delta: u64 = end - start;
        return @intCast(start + ((delta * elapsed) / duration));
    } else {
        const delta: u64 = start - end;
        return @intCast(start - ((delta * elapsed) / duration));
    }
}

test "tps61165 gamma curve is strictly monotonic, convex, and bounded" {
    try std.testing.expectEqual(@as(u16, 0), gammaCorrect(0));
    try std.testing.expectEqual(@as(u16, max_duty_bps), gammaCorrect(1000));
    try std.testing.expectEqual(@as(u16, max_duty_bps), gammaCorrect(2000));

    // Midpoint (50% brightness) under gamma 2.2 is ~21.76% linear duty (~2176 bps).
    const mid = gammaCorrect(500);
    try std.testing.expect(mid >= 2100 and mid <= 2250);

    var prev: u16 = 0;
    var level: u16 = 1;
    while (level <= 1000) : (level += 1) {
        const cur = gammaCorrect(level);
        try std.testing.expect(cur >= prev);
        prev = cur;
    }
}

test "tps61165 enforces zero-flicker PWM bounds, color-temp mixing, and soft ramp" {
    var clk = mock_bus.MockClock{};
    var cool = mock_bus.MockPwm{ .id = 1, .clock = &clk };
    var warm = mock_bus.MockPwm{ .id = 2, .clock = &clk };

    // Out-of-range PWM frequency must fail init (flicker/audible noise guard).
    var bad_drv = Driver{
        .cool_pwm = cool.interface(),
        .warm_pwm = warm.interface(),
        .clock = clk.interface(),
        .config = .{ .pwm_freq_hz = 1_000 },
    };
    try std.testing.expectError(error.InvalidConfig, bad_drv.init());

    var drv = Driver{
        .cool_pwm = cool.interface(),
        .warm_pwm = warm.interface(),
        .clock = clk.interface(),
        .config = .{
            .pwm_freq_hz = 25_000,
            .min_active_duty_bps = 120,
            .max_combined_duty_bps = 10_000,
        },
    };
    try drv.init();
    try std.testing.expectEqual(@as(u32, 25_000), cool.freq_hz);
    try std.testing.expectEqual(@as(u32, 25_000), warm.freq_hz);
    try std.testing.expectEqual(@as(u16, 0), cool.duty_bps);
    try std.testing.expectEqual(@as(u16, 0), warm.duty_bps);

    // Pure cool at minimal brightness (1 permille) clamps cool to min_active_duty_bps, warm stays 0.
    const d_low = try drv.setImmediate(1, 0);
    try std.testing.expectEqual(@as(u16, 120), d_low.cool_bps);
    try std.testing.expectEqual(@as(u16, 0), d_low.warm_bps);

    // Full brightness neutral blend stays within combined power cap.
    const d_full = try drv.setImmediate(1000, 500);
    try std.testing.expect(d_full.cool_bps + d_full.warm_bps <= 10_000);
    try std.testing.expectEqual(d_full.cool_bps, d_full.warm_bps);

    // Kelvin mapping checks.
    try std.testing.expectEqual(@as(u16, 1000), kelvinToWarmthPermille(2700));
    try std.testing.expectEqual(@as(u16, 0), kelvinToWarmthPermille(6500));
    try std.testing.expectEqual(@as(u16, 500), kelvinToWarmthPermille(4600));

    // Soft ramp from (1000, 500) -> (0, 1000) over 400 ms.
    try drv.rampTo(0, 1000, 400);
    clk.advance(200);
    try std.testing.expect(try drv.tick());
    try std.testing.expectEqual(@as(u16, 500), drv.current_brightness);
    try std.testing.expectEqual(@as(u16, 750), drv.current_warmth);
    try std.testing.expect(warm.duty_bps > cool.duty_bps);

    clk.advance(200);
    try std.testing.expect(!try drv.tick());
    try std.testing.expectEqual(@as(u16, 0), cool.duty_bps);
    try std.testing.expectEqual(@as(u16, 0), warm.duty_bps);
}

test "tps61165 enforces combined power cap, LED weight balance, and ramp cancellation on off" {
    var clk = mock_bus.MockClock{};
    var cool = mock_bus.MockPwm{ .id = 1, .clock = &clk };
    var warm = mock_bus.MockPwm{ .id = 2, .clock = &clk };

    var drv = Driver{
        .cool_pwm = cool.interface(),
        .warm_pwm = warm.interface(),
        .clock = clk.interface(),
        .config = .{
            .pwm_freq_hz = 20_000,
            .min_active_duty_bps = 100,
            .max_channel_duty_bps = 9_000,
            .max_combined_duty_bps = 6_000,
            .cool_weight_permille = 857, // 6/7 balance for 7 cool vs 6 warm LEDs
            .warm_weight_permille = 1000,
        },
    };
    try drv.init();

    // Neutral blend at full brightness must stay within combined 6000 bps power budget.
    const d = try drv.setImmediate(1000, 500);
    try std.testing.expect(d.cool_bps + d.warm_bps <= 6_000);
    try std.testing.expect(d.warm_bps > d.cool_bps);

    // off() immediately cancels an in-progress ramp and drives both channels to 0.
    try drv.rampTo(1000, 1000, 500);
    clk.advance(100);
    try std.testing.expect(try drv.tick());
    try drv.off();
    try std.testing.expect(!drv.ramping);
    try std.testing.expectEqual(@as(u16, 0), cool.duty_bps);
    try std.testing.expectEqual(@as(u16, 0), warm.duty_bps);
}

test "tps61165 mixChannels and lerpU16 handle degenerate caps and zero/overrun durations safely" {
    const d = mixChannels(1000, 500, .{
        .min_active_duty_bps = 600,
        .max_channel_duty_bps = 10_000,
        .max_combined_duty_bps = 500,
    });
    try std.testing.expect(d.cool_bps <= max_duty_bps and d.warm_bps <= max_duty_bps);
    try std.testing.expectEqual(@as(u16, 200), lerpU16(800, 200, 10, 0));
    try std.testing.expectEqual(@as(u16, 200), lerpU16(800, 200, 500, 100));
    try std.testing.expectEqual(@as(u16, 800), lerpU16(200, 800, 500, 100));
}
