//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! First-principles physical parameters for the Gaggia Classic E24
//! (SIN035R, 120 V / 60 Hz / 1,350 W, 108 mL lead-free brass boiler,
//! stock ULKA EX5 vibratory pump with internal 1N4007 half-wave diode,
//! and installed Shades 9-bar OPV relief spring).

const std = @import("std");

/// Physical constants for water and brass at espresso operating conditions.
pub const water_cp_j_per_kg_k: f64 = 4186.0;
pub const water_density_kg_per_ml: f64 = 0.001;
pub const water_latent_heat_j_per_kg: f64 = 2_257_000.0;
pub const brass_cp_j_per_kg_k: f64 = 380.0;
pub const atmospheric_bar: f64 = 1.01325;

/// Complete physical parameter set for the E24 SIN035R plant model.
pub const PlantParams = struct {
    // Mains and heater electrical rating (120 V / 60 Hz / 1,350 W)
    mains_voltage_rms_v: f64 = 120.0,
    mains_freq_hz: f64 = 60.0,
    heater_power_max_w: f64 = 1350.0,

    // Thermal plant: 108 mL lead-free brass boiler + grouphead thermal mass
    boiler_volume_ml: f64 = 108.0,
    brass_boiler_mass_kg: f64 = 1.10,
    grouphead_cap_j_per_k: f64 = 310.0,
    boiler_to_group_w_per_k: f64 = 6.5,
    boiler_ambient_w_per_k: f64 = 0.32,
    group_ambient_w_per_k: f64 = 0.45,
    heater_tau_s: f64 = 0.45,
    rtd_tau_s: f64 = 0.80,
    ambient_temp_c: f64 = 22.0,
    inlet_water_temp_c: f64 = 20.0,

    // Steam dynamics (93 degC -> 145-150 degC)
    steam_valve_coeff_kg_per_s_sqrtbar: f64 = 0.00018,

    // Hydraulic plant: ULKA EX5 120 V / 60 Hz (internal 1N4007 half-wave diode)
    ulka_free_flow_ml_per_s: f64 = 10.83,
    ulka_stall_pressure_bar: f64 = 15.0,
    ulka_curve_exponent: f64 = 1.35,

    // Shades 9-bar OPV relief spring
    opv_crack_bar: f64 = 8.85,
    opv_conductance_ml_per_s_bar: f64 = 28.0,

    // Coffee puck & 3-way solenoid hydraulic parameters
    headspace_volume_ml: f64 = 6.5,
    headspace_fill_resistance: f64 = 0.45,
    puck_resistance_bar_per_mls2: f64 = 1.65,
    puck_erosion_fraction: f64 = 0.18,
    puck_erosion_volume_ml: f64 = 45.0,
    channeling_time_s: f64 = -1.0,
    channeling_drop_factor: f64 = 0.45,
    solenoid_vent_coeff_ml_per_s_sqrtbar: f64 = 18.0,
    hydraulic_compliance_ml_per_bar: f64 = 0.35,

    /// Nominal mains full-cycle period (16.667 ms at 60 Hz).
    pub fn fullCycleSeconds(self: PlantParams) f64 {
        return 1.0 / self.mains_freq_hz;
    }

    /// Nominal mains half-cycle period (8.333 ms at 60 Hz).
    pub fn halfCycleSeconds(self: PlantParams) f64 {
        return 0.5 / self.mains_freq_hz;
    }

    /// Nominal heater RMS current (11.25 A for 1,350 W at 120 V).
    pub fn heaterCurrentRmsA(self: PlantParams) f64 {
        return self.heater_power_max_w / self.mains_voltage_rms_v;
    }

    /// Nominal boiler water mass in kg (0.108 kg for 108 mL).
    pub fn nominalWaterMassKg(self: PlantParams) f64 {
        return self.boiler_volume_ml * water_density_kg_per_ml;
    }

    /// Brass boiler shell thermal capacitance in J/K.
    pub fn brassShellCapJPerK(self: PlantParams) f64 {
        return self.brass_boiler_mass_kg * brass_cp_j_per_kg_k;
    }

    /// Instantaneous cold brew-water inlet enthalpy draw in Watts.
    pub fn inletEnthalpyWatts(self: PlantParams, flow_ml_per_s: f64, boiler_temp_c: f64) f64 {
        if (flow_ml_per_s <= 0.0) return 0.0;
        const delta_t = @max(0.0, boiler_temp_c - self.inlet_water_temp_c);
        return flow_ml_per_s * water_density_kg_per_ml * water_cp_j_per_kg_k * delta_t;
    }

    /// ULKA EX5 60 Hz pump flow rate (mL/s) at pressure `pressure_bar` and
    /// effective duty `duty in [0, 1]`.
    pub fn ulkaFlowMlPerS(self: PlantParams, pressure_bar: f64, duty: f64) f64 {
        const clamped_duty = std.math.clamp(duty, 0.0, 1.0);
        if (clamped_duty <= 0.0) return 0.0;
        const p_clamped = std.math.clamp(pressure_bar, 0.0, self.ulka_stall_pressure_bar);
        const norm = 1.0 - (p_clamped / self.ulka_stall_pressure_bar);
        if (norm <= 0.0) return 0.0;
        return clamped_duty * self.ulka_free_flow_ml_per_s * std.math.pow(f64, norm, self.ulka_curve_exponent);
    }

    /// Shades 9-bar OPV relief flow rate (mL/s) returned to the water tank.
    pub fn opvReliefFlowMlPerS(self: PlantParams, pressure_bar: f64) f64 {
        if (pressure_bar <= self.opv_crack_bar) return 0.0;
        return self.opv_conductance_ml_per_s_bar * (pressure_bar - self.opv_crack_bar);
    }

    /// Saturated water vapor pressure in bar (Antoine fit valid 80..170 degC).
    pub fn saturatedSteamPressureBar(temp_c: f64) f64 {
        if (temp_c <= 0.0) return 0.0061;
        const exponent = 11.78 - (3885.7 / (temp_c + 230.17));
        return @exp(exponent);
    }

    /// Validate physical invariants before simulation.
    pub fn validate(self: PlantParams) bool {
        return self.mains_voltage_rms_v > 0.0 and
            self.mains_freq_hz > 0.0 and
            self.heater_power_max_w > 0.0 and
            self.boiler_volume_ml > 0.0 and
            self.brass_boiler_mass_kg > 0.0 and
            self.grouphead_cap_j_per_k > 0.0 and
            self.heater_tau_s > 0.0 and
            self.rtd_tau_s > 0.0 and
            self.ulka_free_flow_ml_per_s > 0.0 and
            self.ulka_stall_pressure_bar > self.opv_crack_bar and
            self.puck_resistance_bar_per_mls2 > 0.0 and
            self.hydraulic_compliance_ml_per_bar > 0.0;
    }
};

test "E24 SIN035R electrical and inlet enthalpy numbers match ticket spec" {
    const p = PlantParams{};
    try std.testing.expect(p.validate());
    try std.testing.expectApproxEqAbs(@as(f64, 11.25), p.heaterCurrentRmsA(), 1e-6);
    try std.testing.expectApproxEqAbs(@as(f64, 0.0083333333), p.halfCycleSeconds(), 1e-6);
    try std.testing.expectApproxEqAbs(@as(f64, 0.0166666667), p.fullCycleSeconds(), 1e-6);
    // ~764 W @ 2.5 mL/s for 93 degC boiler / 20 degC inlet
    const pin = p.inletEnthalpyWatts(2.5, 93.0);
    try std.testing.expectApproxEqAbs(@as(f64, 763.945), pin, 0.5);
    // ULKA EX5 curve monotonic and realistic around 9 bar
    const q0 = p.ulkaFlowMlPerS(0.0, 1.0);
    const q5 = p.ulkaFlowMlPerS(5.0, 1.0);
    const q9 = p.ulkaFlowMlPerS(9.0, 1.0);
    const q15 = p.ulkaFlowMlPerS(15.0, 1.0);
    try std.testing.expect(q0 > q5 and q5 > q9 and q9 > q15);
    try std.testing.expect(q9 > 2.5 and q9 < 3.6);
    try std.testing.expectApproxEqAbs(@as(f64, 0.0), q15, 1e-9);
}
