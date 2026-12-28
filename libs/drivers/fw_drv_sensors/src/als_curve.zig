//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-integer perceptual ALS auto-frontlight hysteresis curve for reflective
//! E-Ink displays (`TPS61165` dual cool/warm LED drivers).
//!
//! Combines:
//! - Weber-Fechner fixed-point Q8.8 `log2(milli_lux)` perceptual mapping
//! - Relative & absolute lux hysteresis bands around the committed anchor lux
//! - Asymmetric brighten-fast / dim-slow dwell timers to suppress shadows & flicker
//! - Reflective daylight auto-shutoff hysteresis (`daylight_off_lux` / `daylight_on_lux`)
//! - Bounded per-tick slew-rate limiting for flicker-free PWM transitions
//! - Manual override latch that auto-releases on large ambient light shifts

const std = @import("std");
const als = @import("als.zig");

pub const Error = error{
    InvalidConfig,
};

pub const CurveConfig = struct {
    /// Minimum relative lux increase (permille of anchor) to trigger brightening (default +18%).
    brighten_hysteresis_permille: u16 = 180,
    /// Minimum relative lux decrease (permille of anchor) to trigger dimming (default -22%).
    dim_hysteresis_permille: u16 = 220,
    /// Minimum absolute ambient delta (milli-lux) to prevent low-lux hunting.
    min_deadband_milli_lux: u32 = 1500,
    /// Dwell time (ms) ambient must remain outside upper band before brightening.
    brighten_dwell_ms: u32 = 400,
    /// Dwell time (ms) ambient must remain outside lower band before dimming.
    dim_dwell_ms: u32 = 1500,
    /// Ambient lux at/above which frontlight turns completely off (bright daylight).
    daylight_off_lux: u32 = 1500,
    /// Ambient lux at/below which frontlight re-enables after daylight shutoff.
    daylight_on_lux: u32 = 1100,
    /// Maximum brightness increase per `stepSlew()` call (permille).
    max_step_up_permille: u16 = 25,
    /// Maximum brightness decrease per `stepSlew()` call (permille).
    max_step_down_permille: u16 = 15,
    /// Maximum warmth shift per `stepSlew()` call (permille).
    max_warmth_step_permille: u16 = 20,
    /// User brightness bias (`-300..+300` permille).
    brightness_bias: i16 = 0,
    /// User warmth bias (`-300..+300` permille, positive = warmer).
    warmth_bias: i16 = 0,
    /// Ambient ratio (`x`) that automatically releases a manual override latch.
    override_release_ratio: u16 = 4,

    pub fn validate(self: CurveConfig) Error!void {
        if (self.daylight_on_lux >= self.daylight_off_lux) return Error.InvalidConfig;
        if (self.dim_hysteresis_permille >= 1000) return Error.InvalidConfig;
        if (self.max_step_up_permille == 0 or self.max_step_down_permille == 0) return Error.InvalidConfig;
        if (self.max_warmth_step_permille == 0) return Error.InvalidConfig;
    }
};

/// Pure-integer fixed-point Q8.8 `log2(value)` for `value >= 1` (`0` returns `0`).
/// Uses `@clz` plus 8-bit linear fractional interpolation between powers of two.
pub fn log2Q8(value: u32) u16 {
    if (value <= 1) return 0;
    const msb: u5 = @intCast(31 - @clz(value));
    const int_part: u16 = @as(u16, msb) << 8;
    const frac_part: u16 = if (msb >= 8)
        @intCast((value >> @as(u5, @intCast(msb - 8))) & 0xFF)
    else
        @intCast((value << @as(u5, @intCast(8 - msb))) & 0xFF);
    return int_part | frac_part;
}

/// Evaluate perceptual E-Ink frontlight `(brightness_permille, warmth_permille)`
/// from ambient `milli_lux` using Weber-Fechner `log2` progression:
/// - Pitch dark (`<= 1 lux`): gentle `120` permille warm glow (`880` warmth)
/// - Indoor rise (`1..256 lux`): logarithmic ramp up to peak `720` permille,
///   gradually cooling warmth from `880` -> `380`
/// - Bright indoor / window (`256..daylight_off_lux`): smooth logarithmic taper
///   down to `80` permille, cool-neutral `220` warmth
pub fn evaluateCurve(
    milli_lux: u32,
    daylight_off_lux: u32,
    brightness_bias: i16,
    warmth_bias: i16,
) als.FrontlightTarget {
    // Shift input so 1 lux (1000 mlux) anchors near Q8 = 10*256.
    const q = log2Q8(@max(milli_lux, 1000));
    const q_dark: u16 = log2Q8(1_000); // 1 lux
    const q_peak: u16 = log2Q8(256_000); // 256 lux
    const q_off: u16 = @max(log2Q8(@max(daylight_off_lux, 300) *| 1000), q_peak + 1);

    var base_bright: u16 = 120;
    var base_warm: u16 = 880;

    if (q <= q_dark) {
        base_bright = 120;
        base_warm = 880;
    } else if (q <= q_peak) {
        const span: u32 = @max(q_peak - q_dark, 1);
        const pos: u32 = q - q_dark;
        base_bright = @intCast(120 + (pos * 600) / span); // 120..720
        base_warm = @intCast(880 - (pos * 500) / span); // 880..380
    } else {
        const span: u32 = @max(q_off - q_peak, 1);
        const pos: u32 = @min(q - q_peak, span);
        base_bright = @intCast(720 - (pos * 640) / span); // 720..80
        base_warm = @intCast(380 - (pos * 160) / span); // 380..220
    }

    const b_adj: i32 = @as(i32, base_bright) + brightness_bias;
    const w_adj: i32 = @as(i32, base_warm) + warmth_bias;
    const brightness: u16 = @intCast(std.math.clamp(b_adj, 0, 1000));
    const warmth: u16 = @intCast(std.math.clamp(w_adj, 0, 1000));
    return splitChannels(brightness, warmth);
}

pub fn splitChannels(brightness: u16, warmth: u16) als.FrontlightTarget {
    const b: u16 = @min(brightness, 1000);
    const w: u16 = @min(warmth, 1000);
    const warm_pwm: u16 = @intCast((@as(u32, b) * w) / 1000);
    const cool_pwm: u16 = b - warm_pwm;
    return .{
        .brightness_permille = b,
        .warmth_permille = w,
        .cool_pwm_permille = cool_pwm,
        .warm_pwm_permille = warm_pwm,
    };
}

const PendingDirection = enum(u2) {
    none = 0,
    brighter = 1,
    dimmer = 2,
};

pub const PerceptualFrontlightCurve = struct {
    cfg: CurveConfig = .{},
    initialized: bool = false,
    anchor_milli_lux: u32 = 0,
    daylight_suppressed: bool = false,
    pending_dir: PendingDirection = .none,
    pending_since_ms: u64 = 0,
    manual_override: bool = false,
    override_anchor_milli_lux: u32 = 0,
    target: als.FrontlightTarget = .{
        .brightness_permille = 0,
        .warmth_permille = 0,
        .cool_pwm_permille = 0,
        .warm_pwm_permille = 0,
    },
    current: als.FrontlightTarget = .{
        .brightness_permille = 0,
        .warmth_permille = 0,
        .cool_pwm_permille = 0,
        .warm_pwm_permille = 0,
    },
    commits: u32 = 0,

    pub fn init(cfg: CurveConfig) Error!PerceptualFrontlightCurve {
        try cfg.validate();
        return .{ .cfg = cfg };
    }

    pub fn reset(self: *PerceptualFrontlightCurve) void {
        self.initialized = false;
        self.anchor_milli_lux = 0;
        self.daylight_suppressed = false;
        self.pending_dir = .none;
        self.pending_since_ms = 0;
        self.manual_override = false;
        self.override_anchor_milli_lux = 0;
        self.target = splitChannels(0, 0);
        self.current = splitChannels(0, 0);
    }

    /// Latch a user-selected manual brightness/warmth until ambient lux shifts
    /// by `cfg.override_release_ratio` or `clearManualOverride()` is called.
    pub fn setManualOverride(self: *PerceptualFrontlightCurve, brightness: u16, warmth: u16, ambient_milli_lux: u32) void {
        self.manual_override = true;
        self.override_anchor_milli_lux = ambient_milli_lux;
        self.pending_dir = .none;
        self.target = splitChannels(brightness, warmth);
        self.current = self.target;
    }

    pub fn clearManualOverride(self: *PerceptualFrontlightCurve) void {
        self.manual_override = false;
        self.pending_dir = .none;
    }

    fn upperThreshold(self: PerceptualFrontlightCurve, anchor: u32) u32 {
        const rel: u64 = (@as(u64, anchor) * self.cfg.brighten_hysteresis_permille) / 1000;
        const delta: u64 = @max(rel, self.cfg.min_deadband_milli_lux);
        return @intCast(@min(@as(u64, anchor) + delta, std.math.maxInt(u32)));
    }

    fn lowerThreshold(self: PerceptualFrontlightCurve, anchor: u32) u32 {
        const rel: u64 = (@as(u64, anchor) * self.cfg.dim_hysteresis_permille) / 1000;
        const delta: u64 = @max(rel, self.cfg.min_deadband_milli_lux);
        return if (anchor > delta) @intCast(anchor - delta) else 0;
    }

    fn computeForAnchor(self: *PerceptualFrontlightCurve, mlux: u32) als.FrontlightTarget {
        const lux: u32 = mlux / 1000;
        if (self.daylight_suppressed) {
            if (lux <= self.cfg.daylight_on_lux) self.daylight_suppressed = false;
        } else if (lux >= self.cfg.daylight_off_lux) {
            self.daylight_suppressed = true;
        }
        if (self.daylight_suppressed) return splitChannels(0, 0);
        return evaluateCurve(mlux, self.cfg.daylight_off_lux, self.cfg.brightness_bias, self.cfg.warmth_bias);
    }

    /// Feed a filtered ambient milli-lux sample at `now_ms`.
    /// Returns the newly committed `FrontlightTarget` only when the hysteresis
    /// band and dwell timer both commit a change; otherwise returns `null`.
    pub fn update(self: *PerceptualFrontlightCurve, milli_lux: u32, now_ms: u64) ?als.FrontlightTarget {
        if (self.manual_override) {
            const ratio: u64 = @max(self.cfg.override_release_ratio, 2);
            const a: u64 = @max(self.override_anchor_milli_lux, 1000);
            const x: u64 = @max(milli_lux, 1000);
            if (x >= a * ratio or a >= x * ratio) {
                self.manual_override = false;
            } else {
                return null;
            }
        }

        if (!self.initialized) {
            self.initialized = true;
            self.anchor_milli_lux = milli_lux;
            self.target = self.computeForAnchor(milli_lux);
            self.current = self.target;
            self.commits +|= 1;
            return self.target;
        }

        const hi = self.upperThreshold(self.anchor_milli_lux);
        const lo = self.lowerThreshold(self.anchor_milli_lux);

        const dir: PendingDirection = if (milli_lux >= hi)
            .brighter
        else if (milli_lux <= lo and milli_lux < self.anchor_milli_lux)
            .dimmer
        else
            .none;

        if (dir == .none) {
            self.pending_dir = .none;
            return null;
        }

        if (self.pending_dir != dir) {
            self.pending_dir = dir;
            self.pending_since_ms = now_ms;
            return null;
        }

        const dwell_req: u32 = switch (dir) {
            .brighter => self.cfg.brighten_dwell_ms,
            .dimmer => self.cfg.dim_dwell_ms,
            .none => 0,
        };
        if (now_ms -| self.pending_since_ms < dwell_req) return null;

        self.anchor_milli_lux = milli_lux;
        self.pending_dir = .none;
        const next = self.computeForAnchor(milli_lux);
        self.target = next;
        self.commits +|= 1;
        return next;
    }

    /// Advance `current` one bounded slew-rate step toward `target`.
    pub fn stepSlew(self: *PerceptualFrontlightCurve) als.FrontlightTarget {
        const cur_b = self.current.brightness_permille;
        const tgt_b = self.target.brightness_permille;
        const next_b: u16 = if (tgt_b > cur_b)
            @min(tgt_b, cur_b +| self.cfg.max_step_up_permille)
        else if (tgt_b < cur_b)
            @max(tgt_b, cur_b -| self.cfg.max_step_down_permille)
        else
            cur_b;

        const cur_w = self.current.warmth_permille;
        const tgt_w = self.target.warmth_permille;
        const next_w: u16 = if (tgt_w > cur_w)
            @min(tgt_w, cur_w +| self.cfg.max_warmth_step_permille)
        else if (tgt_w < cur_w)
            @max(tgt_w, cur_w -| self.cfg.max_warmth_step_permille)
        else
            cur_w;

        self.current = splitChannels(next_b, next_w);
        return self.current;
    }
};

test "log2Q8 is strictly monotonic across powers of two" {
    try std.testing.expectEqual(@as(u16, 0), log2Q8(0));
    try std.testing.expectEqual(@as(u16, 0), log2Q8(1));
    try std.testing.expectEqual(@as(u16, 256), log2Q8(2));
    try std.testing.expectEqual(@as(u16, 10 * 256), log2Q8(1024));
    try std.testing.expect(log2Q8(1500) > log2Q8(1024));
    try std.testing.expect(log2Q8(2048) > log2Q8(1500));
    try std.testing.expect(log2Q8(256_000) > log2Q8(10_000));
}

test "PerceptualFrontlightCurve suppresses in-band flicker and enforces asymmetric dwell" {
    var curve = try PerceptualFrontlightCurve.init(.{
        .brighten_hysteresis_permille = 200,
        .dim_hysteresis_permille = 250,
        .brighten_dwell_ms = 300,
        .dim_dwell_ms = 1200,
    });

    // Initial sample commits immediately at 100 lux.
    const init_target = curve.update(100_000, 0).?;
    try std.testing.expect(init_target.brightness_permille > 350);
    try std.testing.expectEqual(@as(u32, 1), curve.commits);

    // Fluctuations inside [75 lux .. 120 lux] never commit.
    try std.testing.expectEqual(@as(?als.FrontlightTarget, null), curve.update(115_000, 200));
    try std.testing.expectEqual(@as(?als.FrontlightTarget, null), curve.update(80_000, 600));
    try std.testing.expectEqual(@as(u32, 1), curve.commits);

    // Transient shadow below lower band (40 lux) for 500 ms (< 1200 ms dim dwell) is ignored.
    try std.testing.expectEqual(@as(?als.FrontlightTarget, null), curve.update(40_000, 1000));
    try std.testing.expectEqual(@as(?als.FrontlightTarget, null), curve.update(40_000, 1500));
    try std.testing.expectEqual(@as(?als.FrontlightTarget, null), curve.update(100_000, 1600));
    try std.testing.expectEqual(@as(u32, 1), curve.commits);

    // Sustained jump above upper band (250 lux) commits after 300 ms brighten dwell.
    try std.testing.expectEqual(@as(?als.FrontlightTarget, null), curve.update(250_000, 2000));
    try std.testing.expectEqual(@as(?als.FrontlightTarget, null), curve.update(250_000, 2200));
    const bright_target = curve.update(250_000, 2300).?;
    try std.testing.expect(bright_target.brightness_permille > init_target.brightness_permille);
    try std.testing.expect(bright_target.warmth_permille < init_target.warmth_permille);

    // Sustained dimming to dark room (2 lux) requires full 1200 ms dim dwell.
    try std.testing.expectEqual(@as(?als.FrontlightTarget, null), curve.update(2_000, 3000));
    try std.testing.expectEqual(@as(?als.FrontlightTarget, null), curve.update(2_000, 4100));
    const dark_target = curve.update(2_000, 4200).?;
    try std.testing.expect(dark_target.brightness_permille < 250);
    try std.testing.expect(dark_target.warmth_permille > 750);
}

test "PerceptualFrontlightCurve daylight shutoff hysteresis, slew limiter, and manual override auto-release" {
    var curve = try PerceptualFrontlightCurve.init(.{
        .brighten_dwell_ms = 100,
        .dim_dwell_ms = 100,
        .daylight_off_lux = 1500,
        .daylight_on_lux = 1100,
        .max_step_up_permille = 50,
        .max_step_down_permille = 40,
    });
    _ = curve.update(100_000, 0);

    // Enter bright daylight (2000 lux) -> frontlight shuts off.
    _ = curve.update(2_000_000, 100);
    const off_target = curve.update(2_000_000, 250).?;
    try std.testing.expectEqual(@as(u16, 0), off_target.brightness_permille);
    try std.testing.expect(curve.daylight_suppressed);

    // Slew limiter steps smoothly downward rather than jumping to 0 in one tick.
    const first_step = curve.stepSlew();
    try std.testing.expect(first_step.brightness_permille > 0);
    var steps: u32 = 0;
    while (curve.current.brightness_permille > 0 and steps < 50) : (steps += 1) {
        _ = curve.stepSlew();
    }
    try std.testing.expectEqual(@as(u16, 0), curve.current.brightness_permille);

    // Dip to 1300 lux stays suppressed (above 1100 lux re-enable threshold).
    _ = curve.update(1_300_000, 400);
    const still_off = curve.update(1_300_000, 550).?;
    try std.testing.expectEqual(@as(u16, 0), still_off.brightness_permille);
    try std.testing.expect(curve.daylight_suppressed);

    // Drop to 900 lux re-enables frontlight.
    _ = curve.update(900_000, 700);
    const back_on = curve.update(900_000, 850).?;
    try std.testing.expect(back_on.brightness_permille > 0);
    try std.testing.expect(!curve.daylight_suppressed);

    // Manual override holds until ambient shifts >= 4x.
    curve.setManualOverride(600, 500, 100_000);
    try std.testing.expectEqual(@as(?als.FrontlightTarget, null), curve.update(200_000, 1000));
    try std.testing.expect(curve.manual_override);
    _ = curve.update(500_000, 1100); // releases override
    try std.testing.expect(!curve.manual_override);
}

test "CurveConfig rejects invalid thresholds" {
    try std.testing.expectError(Error.InvalidConfig, PerceptualFrontlightCurve.init(.{
        .daylight_on_lux = 1500,
        .daylight_off_lux = 1500,
    }));
    try std.testing.expectError(Error.InvalidConfig, PerceptualFrontlightCurve.init(.{
        .dim_hysteresis_permille = 1000,
    }));
    try std.testing.expectError(Error.InvalidConfig, PerceptualFrontlightCurve.init(.{
        .max_step_up_permille = 0,
    }));
}
