//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig deterministic control laws validated against the E24 plant model:
//! - Full-cycle Bresenham / sigma-delta mains modulator (zero DC component)
//! - PID + pump-coupled cold-water inlet enthalpy feedforward
//! - Full-cycle Bresenham ULKA EX5 pressure/flow PSM controller
//! - DreamSteam high-temperature + micro-pulse replenishment controller

const std = @import("std");
const params_mod = @import("plant_params.zig");

pub const PlantParams = params_mod.PlantParams;

/// First-order full-cycle Bresenham / sigma-delta mains modulator.
///
/// Runs once per full AC cycle (16.667 ms @ 60 Hz) so SSR and triac loads
/// switch strictly on complete mains cycles, eliminating half-wave DC offset
/// on heater loads and maintaining exact long-term average duty.
pub const BresenhamModulator = struct {
    accumulator: f64 = 0.0,
    cycles_total: u64 = 0,
    cycles_fired: u64 = 0,

    pub fn reset(self: *BresenhamModulator) void {
        self.accumulator = 0.0;
        self.cycles_total = 0;
        self.cycles_fired = 0;
    }

    /// Advance one full 60 Hz mains cycle for normalized `duty in [0, 1]`.
    pub fn step(self: *BresenhamModulator, duty: f64) bool {
        const clamped = std.math.clamp(duty, 0.0, 1.0);
        self.cycles_total += 1;
        if (clamped <= 0.0) {
            self.accumulator = 0.0;
            return false;
        }
        if (clamped >= 1.0) {
            self.accumulator = 0.0;
            self.cycles_fired += 1;
            return true;
        }
        self.accumulator += clamped;
        if (self.accumulator >= 1.0) {
            self.accumulator -= 1.0;
            self.cycles_fired += 1;
            return true;
        }
        return false;
    }

    /// Achieved average duty fraction across all stepped cycles.
    pub fn realizedDuty(self: BresenhamModulator) f64 {
        if (self.cycles_total == 0) return 0.0;
        return @as(f64, @floatFromInt(self.cycles_fired)) /
            @as(f64, @floatFromInt(self.cycles_total));
    }
};

/// PID + pump-coupled cold-water inlet enthalpy feedforward boiler controller.
pub const BrewPidConfig = struct {
    kp: f64 = 0.75,
    ki: f64 = 0.12,
    kd: f64 = 0.85,
    deriv_alpha: f64 = 0.15,
    integral_min: f64 = -0.25,
    integral_max: f64 = 0.45,
    feedforward_gain: f64 = 1.12,
    feedforward_enabled: bool = true,
};

pub const BrewController = struct {
    cfg: BrewPidConfig = .{},
    integral: f64 = 0.0,
    prev_temp_c: f64 = 93.0,
    deriv_filt: f64 = 0.0,
    initialized: bool = false,
    modulator: BresenhamModulator = .{},

    pub fn init(cfg: BrewPidConfig, initial_temp_c: f64, steady_duty: f64) BrewController {
        return .{
            .cfg = cfg,
            .integral = std.math.clamp(steady_duty, cfg.integral_min, cfg.integral_max),
            .prev_temp_c = initial_temp_c,
            .deriv_filt = 0.0,
            .initialized = true,
            .modulator = .{},
        };
    }

    /// Compute normalized heater duty `[0, 1]` and fire boolean for one AC cycle.
    pub fn step(
        self: *BrewController,
        plant: PlantParams,
        target_temp_c: f64,
        measured_temp_c: f64,
        est_brew_flow_ml_s: f64,
        dt_s: f64,
    ) struct { duty: f64, fire: bool } {
        if (!self.initialized) {
            self.prev_temp_c = measured_temp_c;
            self.initialized = true;
        }
        const err = target_temp_c - measured_temp_c;

        // Derivative on measurement (avoids setpoint kick on brew->steam steps).
        const raw_deriv = if (dt_s > 0.0) (measured_temp_c - self.prev_temp_c) / dt_s else 0.0;
        self.prev_temp_c = measured_temp_c;
        self.deriv_filt = self.cfg.deriv_alpha * raw_deriv +
            (1.0 - self.cfg.deriv_alpha) * self.deriv_filt;

        // Pump-coupled cold-water inlet enthalpy feedforward.
        const ff_watts = if (self.cfg.feedforward_enabled)
            self.cfg.feedforward_gain * plant.inletEnthalpyWatts(est_brew_flow_ml_s, target_temp_c)
        else
            0.0;
        const ff_duty = ff_watts / plant.heater_power_max_w;

        const p_term = self.cfg.kp * err;
        const d_term = -self.cfg.kd * self.deriv_filt;

        // Conditional integration (anti-windup when actuator saturates).
        const tentative = p_term + self.integral + d_term + ff_duty;
        const saturated_high = tentative >= 1.0 and err > 0.0;
        const saturated_low = tentative <= 0.0 and err < 0.0;
        if (!saturated_high and !saturated_low) {
            self.integral = std.math.clamp(
                self.integral + self.cfg.ki * err * dt_s,
                self.cfg.integral_min,
                self.cfg.integral_max,
            );
        }

        const duty = std.math.clamp(p_term + self.integral + d_term + ff_duty, 0.0, 1.0);
        const fire = self.modulator.step(duty);
        return .{ .duty = duty, .fire = fire };
    }
};

/// Closed-loop ULKA EX5 pressure/flow controller with full-cycle Bresenham PSM.
pub const PumpPsmConfig = struct {
    kp_bar: f64 = 0.22,
    ki_bar: f64 = 0.45,
    max_duty: f64 = 1.0,
};

pub const PumpPsmController = struct {
    cfg: PumpPsmConfig = .{},
    integral: f64 = 0.0,
    modulator: BresenhamModulator = .{},

    pub fn reset(self: *PumpPsmController) void {
        self.integral = 0.0;
        self.modulator.reset();
    }

    /// Track target pressure (bar) or direct open-loop duty when `target_bar <= 0`.
    pub fn stepPressure(
        self: *PumpPsmController,
        target_bar: f64,
        measured_bar: f64,
        feedforward_duty: f64,
        dt_s: f64,
    ) struct { duty: f64, fire: bool } {
        if (target_bar <= 0.0) {
            self.integral = 0.0;
            return .{ .duty = 0.0, .fire = self.modulator.step(0.0) };
        }
        const err = target_bar - measured_bar;
        const tentative = feedforward_duty + self.cfg.kp_bar * err + self.integral;
        const sat_hi = tentative >= self.cfg.max_duty and err > 0.0;
        const sat_lo = tentative <= 0.0 and err < 0.0;
        if (!sat_hi and !sat_lo) {
            self.integral = std.math.clamp(
                self.integral + self.cfg.ki_bar * err * dt_s,
                -0.35,
                0.85,
            );
        }
        const duty = std.math.clamp(
            feedforward_duty + self.cfg.kp_bar * err + self.integral,
            0.0,
            self.cfg.max_duty,
        );
        return .{ .duty = duty, .fire = self.modulator.step(duty) };
    }
};

/// DreamSteam controller: maintains 145-150 degC dry steam pressure while
/// micro-pulsing the ULKA EX5 pump to replenish vaporized boiler mass.
pub const DreamSteamConfig = struct {
    target_temp_c: f64 = 147.0,
    pulse_duty: f64 = 0.035,
    min_water_frac: f64 = 0.72,
    max_water_frac: f64 = 0.92,
};

pub const DreamSteamController = struct {
    cfg: DreamSteamConfig = .{},
    pump_mod: BresenhamModulator = .{},

    /// Returns desired ULKA pump pulse boolean during active steaming.
    pub fn stepPumpPulse(
        self: *DreamSteamController,
        steam_valve_open: bool,
        boiler_temp_c: f64,
        water_frac: f64,
    ) bool {
        if (!steam_valve_open) {
            self.pump_mod.reset();
            return false;
        }
        if (boiler_temp_c < 132.0 or water_frac >= self.cfg.max_water_frac) {
            return self.pump_mod.step(0.0);
        }
        const duty = if (water_frac < self.cfg.min_water_frac)
            self.cfg.pulse_duty * 1.6
        else
            self.cfg.pulse_duty;
        return self.pump_mod.step(duty);
    }
};

test "BresenhamModulator tracks exact duty over 60 Hz cycles" {
    var mod = BresenhamModulator{};
    const duties = [_]f64{ 0.0, 0.125, 0.3333, 0.5, 0.75, 1.0 };
    for (duties) |d| {
        mod.reset();
        var i: usize = 0;
        while (i < 600) : (i += 1) {
            _ = mod.step(d);
        }
        try std.testing.expectApproxEqAbs(d, mod.realizedDuty(), 0.002);
    }
}
