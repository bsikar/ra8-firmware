//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap deterministic PID + pump-coupled inlet-water feedforward boiler
//! controller, pressure profiler, 4 curated v1 profiles, DreamSteam mode, and
//! UI-independent House Default (93.0 C / 9.0 bar) fallback.

const std = @import("std");

pub const house_default_temp_c: f32 = 93.0;
pub const house_default_pressure_bar: f32 = 9.0;
pub const default_steam_temp_c: f32 = 148.0;
pub const min_brew_temp_c: f32 = 80.0;
pub const max_brew_temp_c: f32 = 100.0;
pub const min_steam_temp_c: f32 = 130.0;
pub const max_steam_temp_c: f32 = 155.0;
pub const min_pressure_bar: f32 = 1.0;
pub const max_pressure_bar: f32 = 12.0;

pub const ProfileId = enum(u8) {
    flat_9bar = 0,
    blooming = 1,
    londinium = 2,
    turbo = 3,
};

/// Fixed-layout espresso extraction profile (no heap strings or slices).
pub const EspressoProfile = struct {
    id: ProfileId,
    brew_temp_c: f32,
    preinfusion_ms: u32,
    preinfusion_bar: f32,
    bloom_pause_ms: u32,
    peak_bar: f32,
    end_bar: f32,
    target_shot_ms: u32,
};

/// Four curated v1 profiles plus House Default (index 0: 93 C / 9 bar flat).
pub const curated_profiles = [4]EspressoProfile{
    // 0: House Default / 9-bar Flat
    .{
        .id = .flat_9bar,
        .brew_temp_c = house_default_temp_c,
        .preinfusion_ms = 0,
        .preinfusion_bar = house_default_pressure_bar,
        .bloom_pause_ms = 0,
        .peak_bar = house_default_pressure_bar,
        .end_bar = house_default_pressure_bar,
        .target_shot_ms = 30_000,
    },
    // 1: Blooming Espresso (low-pressure soak + zero-flow bloom + 8.5 bar)
    .{
        .id = .blooming,
        .brew_temp_c = 93.0,
        .preinfusion_ms = 4_000,
        .preinfusion_bar = 2.0,
        .bloom_pause_ms = 6_000,
        .peak_bar = 8.5,
        .end_bar = 7.5,
        .target_shot_ms = 36_000,
    },
    // 2: Londinium Lever Decline (3 bar preinfusion -> 9 bar peak -> 6 bar taper)
    .{
        .id = .londinium,
        .brew_temp_c = 93.5,
        .preinfusion_ms = 5_000,
        .preinfusion_bar = 3.0,
        .bloom_pause_ms = 0,
        .peak_bar = 9.0,
        .end_bar = 6.0,
        .target_shot_ms = 32_000,
    },
    // 3: Turbo Shot (91.5 C, 6 bar flat, fast 18 s extraction)
    .{
        .id = .turbo,
        .brew_temp_c = 91.5,
        .preinfusion_ms = 0,
        .preinfusion_bar = 6.0,
        .bloom_pause_ms = 0,
        .peak_bar = 6.0,
        .end_bar = 6.0,
        .target_shot_ms = 18_000,
    },
};

/// Compute target grouphead pressure (bar) at `elapsed_ms` into a shot.
pub fn profileTargetPressure(profile: EspressoProfile, elapsed_ms: u32) f32 {
    if (elapsed_ms < profile.preinfusion_ms) {
        return profile.preinfusion_bar;
    }
    const after_pi = elapsed_ms - profile.preinfusion_ms;
    if (after_pi < profile.bloom_pause_ms) {
        return 0.0;
    }
    const main_elapsed = after_pi - profile.bloom_pause_ms;
    const total_pre = profile.preinfusion_ms + profile.bloom_pause_ms;
    const main_dur = if (profile.target_shot_ms > total_pre)
        profile.target_shot_ms - total_pre
    else
        1;
    if (main_elapsed >= main_dur) {
        return profile.end_bar;
    }
    const frac = @as(f32, @floatFromInt(main_elapsed)) / @as(f32, @floatFromInt(main_dur));
    return profile.peak_bar + frac * (profile.end_bar - profile.peak_bar);
}

/// Gains for E24 108 mL brass boiler (1,350 W) thermal PID + inlet feedforward.
pub const BoilerPidConfig = struct {
    /// Proportional gain (permille / C; 120 = 12% per C).
    kp_permille_per_c: f32 = 120.0,
    /// Integral gain (permille / (C * s)).
    ki_permille_per_c_s: f32 = 10.0,
    /// Derivative gain (permille * s / C), applied on measurement to avoid setpoint kick.
    kd_permille_s_per_c: f32 = 35.0,
    /// Integral clamp in permille.
    i_min_permille: f32 = -200.0,
    i_max_permille: f32 = 400.0,
    /// Pump-coupled cold-water inlet enthalpy feedforward: permille heater boost
    /// at 100% pump duty (~764 W cold-water load / 1350 W heater = ~565 permille).
    feedforward_permille_at_full_pump: f32 = 550.0,
    /// Low-pass filter alpha for derivative term.
    d_alpha: f32 = 0.25,
};

/// Deterministic zero-heap boiler thermal PID controller.
pub const BoilerPid = struct {
    cfg: BoilerPidConfig = .{},
    integral: f32 = 0.0,
    prev_temp_c: f32 = 0.0,
    d_filtered: f32 = 0.0,
    initialized: bool = false,

    pub fn init(cfg: BoilerPidConfig) BoilerPid {
        return .{ .cfg = cfg };
    }

    pub fn reset(self: *BoilerPid) void {
        self.integral = 0.0;
        self.d_filtered = 0.0;
        self.initialized = false;
    }

    /// Compute boiler SSR duty in permille `[0..1000]`.
    /// `pump_duty_permille` injects cold-water enthalpy feedforward during active flow.
    pub fn step(
        self: *BoilerPid,
        setpoint_c: f32,
        measured_c: f32,
        dt_s: f32,
        pump_duty_permille: u16,
    ) u16 {
        if (dt_s <= 0.0) return 0;

        const err = setpoint_c - measured_c;
        const p_term = self.cfg.kp_permille_per_c * err;

        var d_term: f32 = 0.0;
        if (self.initialized) {
            const d_meas = (measured_c - self.prev_temp_c) / dt_s;
            self.d_filtered = self.cfg.d_alpha * d_meas + (1.0 - self.cfg.d_alpha) * self.d_filtered;
            d_term = -self.cfg.kd_permille_s_per_c * self.d_filtered;
        } else {
            self.initialized = true;
            self.d_filtered = 0.0;
        }
        self.prev_temp_c = measured_c;

        const pump_frac = @as(f32, @floatFromInt(@min(pump_duty_permille, 1000))) / 1000.0;
        const ff_term = self.cfg.feedforward_permille_at_full_pump * pump_frac;

        const unclamped_pre_i = p_term + self.integral + d_term + ff_term;
        // Conditional anti-windup: only integrate if not pushing further into saturation.
        const sat_high = unclamped_pre_i >= 1000.0 and err > 0.0;
        const sat_low = unclamped_pre_i <= 0.0 and err < 0.0;
        if (!sat_high and !sat_low) {
            self.integral += self.cfg.ki_permille_per_c_s * err * dt_s;
            self.integral = std.math.clamp(self.integral, self.cfg.i_min_permille, self.cfg.i_max_permille);
        }

        const total = std.math.clamp(p_term + self.integral + d_term + ff_term, 0.0, 1000.0);
        return @intFromFloat(@round(total));
    }
};

/// Closed-loop pressure controller for ULKA PSM or BLDC PWM duty `[0..1000]`.
pub const PressurePid = struct {
    kp_permille_per_bar: f32 = 160.0,
    ki_permille_per_bar_s: f32 = 90.0,
    ff_permille_per_bar: f32 = 65.0,
    integral: f32 = 0.0,

    pub fn reset(self: *PressurePid) void {
        self.integral = 0.0;
    }

    pub fn step(self: *PressurePid, target_bar: f32, measured_bar: f32, dt_s: f32) u16 {
        if (target_bar <= 0.05 or dt_s <= 0.0) {
            self.integral = 0.0;
            return 0;
        }
        const err = target_bar - measured_bar;
        const ff = self.ff_permille_per_bar * target_bar;
        const p_term = self.kp_permille_per_bar * err;
        const pre = ff + p_term + self.integral;
        const sat_high = pre >= 1000.0 and err > 0.0;
        const sat_low = pre <= 0.0 and err < 0.0;
        if (!sat_high and !sat_low) {
            self.integral = std.math.clamp(self.integral + self.ki_permille_per_bar_s * err * dt_s, -300.0, 450.0);
        }
        const total = std.math.clamp(ff + p_term + self.integral, 0.0, 1000.0);
        return @intFromFloat(@round(total));
    }
};

test "BoilerPid injects pump-coupled feedforward and clamps anti-windup" {
    var pid = BoilerPid.init(.{});
    // At exact setpoint with zero pump -> 0 duty.
    const idle_duty = pid.step(93.0, 93.0, 0.1, 0);
    try std.testing.expectEqual(@as(u16, 0), idle_duty);

    // At exact setpoint with 100% pump -> feedforward ~550 permille.
    const brew_duty = pid.step(93.0, 93.0, 0.1, 1000);
    try std.testing.expectEqual(@as(u16, 550), brew_duty);

    // Large cold error saturates at 1000 without runaway integral.
    var i: usize = 0;
    while (i < 500) : (i += 1) {
        _ = pid.step(93.0, 25.0, 0.1, 0);
    }
    try std.testing.expect(pid.integral <= pid.cfg.i_max_permille);
}

test "Curated profiles produce expected pressure curves" {
    const blooming = curated_profiles[@backingInt(ProfileId.blooming)];
    try std.testing.expectApproxEqAbs(@as(f32, 2.0), profileTargetPressure(blooming, 2_000), 0.01);
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), profileTargetPressure(blooming, 6_000), 0.01);
    try std.testing.expectApproxEqAbs(@as(f32, 8.5), profileTargetPressure(blooming, 10_000), 0.01);

    const londinium = curated_profiles[@backingInt(ProfileId.londinium)];
    try std.testing.expectApproxEqAbs(@as(f32, 3.0), profileTargetPressure(londinium, 1_000), 0.01);
    try std.testing.expectApproxEqAbs(@as(f32, 9.0), profileTargetPressure(londinium, 5_000), 0.01);
    try std.testing.expectApproxEqAbs(@as(f32, 6.0), profileTargetPressure(londinium, 32_000), 0.01);
}

test "PressurePid tracks 9 bar and cuts to zero during bloom pause" {
    var pp = PressurePid{};
    const d_low = pp.step(9.0, 0.0, 0.05);
    try std.testing.expect(d_low >= 900);
    const d_pause = pp.step(0.0, 2.0, 0.05);
    try std.testing.expectEqual(@as(u16, 0), d_pause);
}
