//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig first-principles thermal and hydraulic plant model for Brighton's
//! Gaggia Classic E24 (SIN035R, 120 V / 60 Hz / 1,350 W, 108 mL brass boiler,
//! ULKA EX5 60 Hz pump, Shades 9-bar OPV, 3-way solenoid).
//!
//! Zero heap allocation, freestanding-safe, deterministic at 60 Hz full-cycle
//! resolution (16.667 ms steps with 4x hydraulic sub-stepping).

const std = @import("std");
pub const params_mod = @import("plant_params.zig");
pub const control_mod = @import("control_laws.zig");
pub const profiles_mod = @import("profiles.zig");

pub const PlantParams = params_mod.PlantParams;
pub const BresenhamModulator = control_mod.BresenhamModulator;
pub const BrewPidConfig = control_mod.BrewPidConfig;
pub const BrewController = control_mod.BrewController;
pub const PumpPsmConfig = control_mod.PumpPsmConfig;
pub const PumpPsmController = control_mod.PumpPsmController;
pub const DreamSteamConfig = control_mod.DreamSteamConfig;
pub const DreamSteamController = control_mod.DreamSteamController;
pub const ProfileKind = profiles_mod.ProfileKind;
pub const ProfileSpec = profiles_mod.ProfileSpec;
pub const ProfileCommand = profiles_mod.ProfileCommand;

pub const PlantInputs = struct {
    heater_on: bool = false,
    pump_on: bool = false,
    solenoid_open: bool = false,
    steam_valve_open: bool = false,
    blind_basket: bool = false,
};

pub const PlantOutputs = struct {
    boiler_temp_c: f64,
    group_temp_c: f64,
    rtd_temp_c: f64,
    pressure_bar: f64,
    pump_flow_ml_s: f64,
    opv_flow_ml_s: f64,
    puck_flow_ml_s: f64,
    vent_flow_ml_s: f64,
    steam_flow_g_s: f64,
    inlet_enthalpy_w: f64,
    boiler_dt_dt_c_s: f64,
    water_mass_kg: f64,
    yield_ml: f64,
};

pub const PlantState = struct {
    boiler_temp_c: f64,
    group_temp_c: f64,
    rtd_temp_c: f64,
    heater_delivered_w: f64,
    water_mass_kg: f64,
    pressure_bar: f64,
    headspace_fill_ml: f64,
    yield_ml: f64,
    shot_elapsed_s: f64,
    prev_boiler_temp_c: f64,
};

pub const EspressoPlant = struct {
    params: PlantParams,
    state: PlantState,

    pub fn initEquilibrium(params: PlantParams, boiler_temp_c: f64) EspressoPlant {
        const g_bg = params.boiler_to_group_w_per_k;
        const g_ga = params.group_ambient_w_per_k;
        const group_eq = (g_bg * boiler_temp_c + g_ga * params.ambient_temp_c) / (g_bg + g_ga);
        const loss_w = params.boiler_ambient_w_per_k * (boiler_temp_c - params.ambient_temp_c) +
            g_bg * (boiler_temp_c - group_eq);
        return .{
            .params = params,
            .state = .{
                .boiler_temp_c = boiler_temp_c,
                .group_temp_c = group_eq,
                .rtd_temp_c = boiler_temp_c,
                .heater_delivered_w = @max(0.0, loss_w),
                .water_mass_kg = params.nominalWaterMassKg(),
                .pressure_bar = 0.0,
                .headspace_fill_ml = 0.0,
                .yield_ml = 0.0,
                .shot_elapsed_s = 0.0,
                .prev_boiler_temp_c = boiler_temp_c,
            },
        };
    }

    pub fn resetShotHydraulics(self: *EspressoPlant) void {
        self.state.pressure_bar = 0.0;
        self.state.headspace_fill_ml = 0.0;
        self.state.yield_ml = 0.0;
        self.state.shot_elapsed_s = 0.0;
    }

    /// Compute instantaneous puck hydraulic resistance `R = P / Q^2`.
    pub fn effectivePuckResistance(self: EspressoPlant) f64 {
        if (self.state.headspace_fill_ml < self.params.headspace_volume_ml) {
            return self.params.headspace_fill_resistance;
        }
        const erosion_norm = std.math.clamp(
            self.state.yield_ml / self.params.puck_erosion_volume_ml,
            0.0,
            1.0,
        );
        var r = self.params.puck_resistance_bar_per_mls2 *
            (1.0 - self.params.puck_erosion_fraction * erosion_norm);

        if (self.params.channeling_time_s >= 0.0 and
            self.state.shot_elapsed_s >= self.params.channeling_time_s)
        {
            const dt_chan = self.state.shot_elapsed_s - self.params.channeling_time_s;
            const ramp = std.math.clamp(dt_chan / 1.0, 0.0, 1.0);
            r *= 1.0 - ramp * (1.0 - self.params.channeling_drop_factor);
        }
        return @max(0.05, r);
    }

    /// Advance the coupled hydraulic and thermal ODEs by `dt_s` (typically 1/60 s).
    pub fn step(self: *EspressoPlant, inputs: PlantInputs, dt_s: f64) PlantOutputs {
        const sub_steps: usize = 4;
        const h = dt_s / @as(f64, @floatFromInt(sub_steps));

        var sum_pump: f64 = 0.0;
        var sum_opv: f64 = 0.0;
        var sum_puck: f64 = 0.0;
        var sum_vent: f64 = 0.0;
        var sum_boiler_in: f64 = 0.0;

        const pump_duty: f64 = if (inputs.pump_on) 1.0 else 0.0;

        var k: usize = 0;
        while (k < sub_steps) : (k += 1) {
            if (inputs.solenoid_open) {
                self.state.shot_elapsed_s += h;
            }
            const p_cur = self.state.pressure_bar;
            const q_pump = self.params.ulkaFlowMlPerS(p_cur, pump_duty);
            const q_opv = self.params.opvReliefFlowMlPerS(p_cur);

            var q_puck: f64 = 0.0;
            var q_vent: f64 = 0.0;

            if (inputs.solenoid_open) {
                if (!inputs.blind_basket and p_cur > 0.0) {
                    const r_eff = self.effectivePuckResistance();
                    q_puck = @sqrt(p_cur / r_eff);
                }
            } else {
                if (p_cur > 0.0) {
                    q_vent = self.params.solenoid_vent_coeff_ml_per_s_sqrtbar * @sqrt(p_cur);
                }
            }

            const q_net = if (inputs.solenoid_open)
                (q_pump - q_opv - q_puck)
            else
                (-q_vent);

            const dp = (q_net / self.params.hydraulic_compliance_ml_per_bar) * h;
            self.state.pressure_bar = std.math.clamp(
                p_cur + dp,
                0.0,
                self.params.ulka_stall_pressure_bar,
            );

            if (inputs.solenoid_open and q_puck > 0.0) {
                const dv = q_puck * h;
                if (self.state.headspace_fill_ml < self.params.headspace_volume_ml) {
                    const rem = self.params.headspace_volume_ml - self.state.headspace_fill_ml;
                    if (dv <= rem) {
                        self.state.headspace_fill_ml += dv;
                    } else {
                        self.state.headspace_fill_ml = self.params.headspace_volume_ml;
                        self.state.yield_ml += (dv - rem);
                    }
                } else {
                    self.state.yield_ml += dv;
                }
            }

            const q_boiler_in = if (inputs.solenoid_open)
                q_puck
            else if (inputs.steam_valve_open and inputs.pump_on)
                self.params.ulkaFlowMlPerS(
                    PlantParams.saturatedSteamPressureBar(self.state.boiler_temp_c),
                    1.0,
                )
            else
                0.0;

            sum_pump += q_pump;
            sum_opv += q_opv;
            sum_puck += q_puck;
            sum_vent += q_vent;
            sum_boiler_in += q_boiler_in;
        }

        const inv_sub = 1.0 / @as(f64, @floatFromInt(sub_steps));
        const avg_pump = sum_pump * inv_sub;
        const avg_opv = sum_opv * inv_sub;
        const avg_puck = sum_puck * inv_sub;
        const avg_vent = sum_vent * inv_sub;
        const avg_boiler_in = sum_boiler_in * inv_sub;

        const heater_cmd_w = if (inputs.heater_on) self.params.heater_power_max_w else 0.0;
        const alpha_h = dt_s / (self.params.heater_tau_s + dt_s);
        self.state.heater_delivered_w += alpha_h * (heater_cmd_w - self.state.heater_delivered_w);

        var steam_mdot_kg_s: f64 = 0.0;
        if (inputs.steam_valve_open and self.state.boiler_temp_c > 100.0 and
            self.state.water_mass_kg > 0.01)
        {
            const p_sat = PlantParams.saturatedSteamPressureBar(self.state.boiler_temp_c);
            if (p_sat > params_mod.atmospheric_bar) {
                steam_mdot_kg_s = self.params.steam_valve_coeff_kg_per_s_sqrtbar *
                    @sqrt(p_sat - params_mod.atmospheric_bar);
            }
        }
        const p_steam_w = steam_mdot_kg_s * params_mod.water_latent_heat_j_per_kg;

        if (!inputs.solenoid_open) {
            const dm_in = avg_boiler_in * params_mod.water_density_kg_per_ml * dt_s;
            const dm_out = steam_mdot_kg_s * dt_s;
            self.state.water_mass_kg = std.math.clamp(
                self.state.water_mass_kg + dm_in - dm_out,
                0.005,
                self.params.nominalWaterMassKg(),
            );
        }

        const p_inlet_w = self.params.inletEnthalpyWatts(avg_boiler_in, self.state.boiler_temp_c);
        const q_bg_w = self.params.boiler_to_group_w_per_k *
            (self.state.boiler_temp_c - self.state.group_temp_c);
        const q_b_amb_w = self.params.boiler_ambient_w_per_k *
            (self.state.boiler_temp_c - self.params.ambient_temp_c);
        const q_g_amb_w = self.params.group_ambient_w_per_k *
            (self.state.group_temp_c - self.params.ambient_temp_c);

        const c_boiler = self.state.water_mass_kg * params_mod.water_cp_j_per_kg_k +
            self.params.brassShellCapJPerK();
        const prev_t = self.state.boiler_temp_c;
        const dt_boiler_dt = (self.state.heater_delivered_w - p_inlet_w - p_steam_w - q_bg_w - q_b_amb_w) / c_boiler;
        const dt_group_dt = (q_bg_w - q_g_amb_w) / self.params.grouphead_cap_j_per_k;

        self.state.prev_boiler_temp_c = prev_t;
        self.state.boiler_temp_c += dt_boiler_dt * dt_s;
        self.state.group_temp_c += dt_group_dt * dt_s;

        const alpha_rtd = dt_s / (self.params.rtd_tau_s + dt_s);
        self.state.rtd_temp_c += alpha_rtd * (self.state.boiler_temp_c - self.state.rtd_temp_c);

        return .{
            .boiler_temp_c = self.state.boiler_temp_c,
            .group_temp_c = self.state.group_temp_c,
            .rtd_temp_c = self.state.rtd_temp_c,
            .pressure_bar = self.state.pressure_bar,
            .pump_flow_ml_s = avg_pump,
            .opv_flow_ml_s = avg_opv,
            .puck_flow_ml_s = avg_puck,
            .vent_flow_ml_s = avg_vent,
            .steam_flow_g_s = steam_mdot_kg_s * 1000.0,
            .inlet_enthalpy_w = p_inlet_w,
            .boiler_dt_dt_c_s = dt_boiler_dt,
            .water_mass_kg = self.state.water_mass_kg,
            .yield_ml = self.state.yield_ml,
        };
    }
};

pub const SimulationSummary = struct {
    profile: ProfileKind,
    steady_state_error_max_c: f64,
    shot_temp_min_c: f64,
    shot_temp_max_c: f64,
    shot_droop_c: f64,
    peak_pressure_bar: f64,
    final_vent_pressure_bar: f64,
    total_yield_ml: f64,
    peak_temp_c: f64,
    steam_end_temp_c: f64,
    min_water_fraction: f64,
    heater_avg_duty: f64,
};

/// Run a full deterministic 60 Hz profile sweep (preheat -> active -> vent).
pub fn runProfileSweep(
    kind: ProfileKind,
    pid_cfg: BrewPidConfig,
) SimulationSummary {
    const spec = profiles_mod.specFor(kind);
    var params = PlantParams{};
    params.puck_resistance_bar_per_mls2 = spec.puck_resistance_bar_per_mls2;

    var plant = EspressoPlant.initEquilibrium(params, spec.target_brew_temp_c);
    const steady_duty = plant.state.heater_delivered_w / params.heater_power_max_w;
    var brew_ctrl = BrewController.init(pid_cfg, spec.target_brew_temp_c, steady_duty);
    var pump_ctrl = PumpPsmController{};
    var steam_ctrl = DreamSteamController{};

    const dt = params.fullCycleSeconds();
    const total_s = spec.preheat_s + spec.active_s + spec.post_vent_s;
    const total_steps: usize = @intFromFloat(@round(total_s * params.mains_freq_hz));

    var ss_err_max: f64 = 0.0;
    var shot_t_min: f64 = 999.0;
    var shot_t_max: f64 = -999.0;
    var peak_p: f64 = 0.0;
    var peak_t: f64 = 0.0;
    var steam_end_t: f64 = spec.target_brew_temp_c;
    var min_water_frac: f64 = 1.0;
    var last_puck_flow: f64 = 0.0;
    var last_out: PlantOutputs = undefined;

    var step_idx: usize = 0;
    while (step_idx < total_steps) : (step_idx += 1) {
        const t_total = @as(f64, @floatFromInt(step_idx)) * dt;
        const t_shot = t_total - spec.preheat_s;
        const cmd = profiles_mod.commandAt(spec, t_shot);

        const water_frac = plant.state.water_mass_kg / params.nominalWaterMassKg();
        const pump_fire = if (cmd.use_dreamsteam)
            steam_ctrl.stepPumpPulse(cmd.steam_valve_open, plant.state.boiler_temp_c, water_frac)
        else
            pump_ctrl.stepPressure(
                cmd.target_pressure_bar,
                plant.state.pressure_bar,
                cmd.pump_ff_duty,
                dt,
            ).fire;

        const est_flow = if (cmd.solenoid_open) last_puck_flow else 0.0;
        const heater_res = brew_ctrl.step(
            params,
            cmd.target_temp_c,
            plant.state.rtd_temp_c,
            est_flow,
            dt,
        );

        last_out = plant.step(.{
            .heater_on = heater_res.fire,
            .pump_on = pump_fire,
            .solenoid_open = cmd.solenoid_open,
            .steam_valve_open = cmd.steam_valve_open,
        }, dt);
        last_puck_flow = last_out.puck_flow_ml_s;

        if (t_shot < 0.0 and t_total >= spec.preheat_s * 0.5) {
            const err = @abs(last_out.boiler_temp_c - spec.target_brew_temp_c);
            if (err > ss_err_max) ss_err_max = err;
        }
        if (t_shot >= 0.0 and t_shot < spec.active_s) {
            if (last_out.boiler_temp_c < shot_t_min) shot_t_min = last_out.boiler_temp_c;
            if (last_out.boiler_temp_c > shot_t_max) shot_t_max = last_out.boiler_temp_c;
            if (last_out.pressure_bar > peak_p) peak_p = last_out.pressure_bar;
            if (cmd.steam_valve_open) steam_end_t = last_out.boiler_temp_c;
        }
        if (last_out.boiler_temp_c > peak_t) peak_t = last_out.boiler_temp_c;
        if (water_frac < min_water_frac) min_water_frac = water_frac;
    }

    const droop = @max(0.0, spec.target_brew_temp_c - shot_t_min);
    return .{
        .profile = kind,
        .steady_state_error_max_c = ss_err_max,
        .shot_temp_min_c = shot_t_min,
        .shot_temp_max_c = shot_t_max,
        .shot_droop_c = droop,
        .peak_pressure_bar = peak_p,
        .final_vent_pressure_bar = last_out.pressure_bar,
        .total_yield_ml = last_out.yield_ml,
        .peak_temp_c = peak_t,
        .steam_end_temp_c = steam_end_t,
        .min_water_fraction = min_water_frac,
        .heater_avg_duty = brew_ctrl.modulator.realizedDuty(),
    };
}

test {
    _ = params_mod;
    _ = control_mod;
    _ = profiles_mod;
}

test "9-bar flat holds steady-state within 0.2 degC and intra-shot droop under 0.5 degC" {
    const with_ff = runProfileSweep(.flat_9bar, .{ .feedforward_enabled = true });
    const no_ff = runProfileSweep(.flat_9bar, .{ .feedforward_enabled = false });

    try std.testing.expect(with_ff.steady_state_error_max_c <= 0.20);
    try std.testing.expect(with_ff.shot_droop_c < 0.50);
    try std.testing.expect(with_ff.shot_droop_c < no_ff.shot_droop_c);
    try std.testing.expect(with_ff.peak_pressure_bar >= 8.6 and with_ff.peak_pressure_bar <= 9.25);
    try std.testing.expect(with_ff.final_vent_pressure_bar < 0.25);
    try std.testing.expect(with_ff.total_yield_ml >= 30.0 and with_ff.total_yield_ml <= 75.0);
}

test "all 5 profiles pass thermal, hydraulic, and vent invariants" {
    const blooming = runProfileSweep(.blooming, .{ .feedforward_enabled = true });
    try std.testing.expect(blooming.steady_state_error_max_c <= 0.20);
    try std.testing.expect(blooming.shot_droop_c < 0.50);
    try std.testing.expect(blooming.peak_pressure_bar >= 7.8 and blooming.peak_pressure_bar <= 9.2);
    try std.testing.expect(blooming.final_vent_pressure_bar < 0.25);

    const londinium = runProfileSweep(.londinium, .{ .feedforward_enabled = true });
    try std.testing.expect(londinium.steady_state_error_max_c <= 0.20);
    try std.testing.expect(londinium.shot_droop_c < 0.50);
    try std.testing.expect(londinium.peak_pressure_bar >= 8.4 and londinium.peak_pressure_bar <= 9.25);
    try std.testing.expect(londinium.final_vent_pressure_bar < 0.25);

    const turbo = runProfileSweep(.turbo, .{ .feedforward_enabled = true });
    try std.testing.expect(turbo.steady_state_error_max_c <= 0.20);
    try std.testing.expect(turbo.shot_droop_c < 0.50);
    try std.testing.expect(turbo.peak_pressure_bar >= 5.4 and turbo.peak_pressure_bar <= 6.8);
    try std.testing.expect(turbo.total_yield_ml >= 35.0);

    const steam = runProfileSweep(.dreamsteam, .{ .feedforward_enabled = true });
    try std.testing.expect(steam.peak_temp_c >= 145.0 and steam.peak_temp_c <= 152.0);
    try std.testing.expect(steam.steam_end_temp_c >= 136.0);
    try std.testing.expect(steam.min_water_fraction >= 0.65);
}

test "Shades 9-bar OPV caps blind-basket pressure near 9.0 bar and 3-way solenoid vents fast" {
    const params = PlantParams{};
    var plant = EspressoPlant.initEquilibrium(params, 93.0);
    const dt = params.fullCycleSeconds();

    var max_p: f64 = 0.0;
    var i: usize = 0;
    while (i < 300) : (i += 1) {
        const out = plant.step(.{
            .heater_on = false,
            .pump_on = true,
            .solenoid_open = true,
            .blind_basket = true,
        }, dt);
        if (out.pressure_bar > max_p) max_p = out.pressure_bar;
    }
    try std.testing.expect(max_p >= 8.85 and max_p <= 9.15);

    var vent_p: f64 = max_p;
    var j: usize = 0;
    while (j < 21) : (j += 1) {
        vent_p = plant.step(.{
            .heater_on = false,
            .pump_on = false,
            .solenoid_open = false,
            .blind_basket = true,
        }, dt).pressure_bar;
    }
    try std.testing.expect(vent_p < 0.5);
}

test "channeling drops puck resistance and spikes flow while dry-fire spikes thermal slope" {
    var chan_params = PlantParams{};
    chan_params.channeling_time_s = 10.0;
    chan_params.channeling_drop_factor = 0.40;
    var plant = EspressoPlant.initEquilibrium(chan_params, 93.0);
    const dt = chan_params.fullCycleSeconds();

    var flow_before: f64 = 0.0;
    var flow_after: f64 = 0.0;
    var i: usize = 0;
    while (i < 900) : (i += 1) {
        const out = plant.step(.{
            .heater_on = false,
            .pump_on = true,
            .solenoid_open = true,
        }, dt);
        if (i == 540) flow_before = out.puck_flow_ml_s;
        if (i == 840) flow_after = out.puck_flow_ml_s;
    }
    try std.testing.expect(flow_after > flow_before * 1.15);

    var wet = EspressoPlant.initEquilibrium(PlantParams{}, 93.0);
    wet.state.heater_delivered_w = 1350.0;
    const wet_slope = wet.step(.{ .heater_on = true }, dt).boiler_dt_dt_c_s;

    var dry = EspressoPlant.initEquilibrium(PlantParams{}, 93.0);
    dry.state.water_mass_kg = 0.010;
    dry.state.heater_delivered_w = 1350.0;
    const dry_slope = dry.step(.{ .heater_on = true }, dt).boiler_dt_dt_c_s;

    try std.testing.expect(dry_slope > wet_slope * 1.8);
}
