//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coordinated BQ25798 / TPS25751S brownout and thermal-derating FSM.
//! Combines USB-C PD contract telemetry (`TPS25751S`), charger DPM/ADC/fault
//! state (`BQ25798`), JEITA pack temperature policy, and enclosure thermal
//! tiers (`TMP1075`) into a single deterministic, dwell-gated control loop
//! with zero heap allocation and strict 2S LiPo safety clamping.

const std = @import("std");
const bq25798 = @import("bq25798.zig");
const tps25751s = @import("tps25751s.zig");
const tmp1075 = @import("tmp1075.zig");
const bus = @import("bus.zig");
const mock = @import("mock.zig");

pub const Error = error{
    InvalidConfig,
};

pub const FsmState = enum(u8) {
    normal,
    input_brownout_shed,
    thermal_derate,
    pd_fault_hiz,
    critical_shutdown,
};

pub const Config = struct {
    /// Nominal 2S pack charge voltage target (mV, clamped to 6000..8400 mV).
    base_charge_voltage_mv: u16 = 8400,
    /// Nominal 2S pack charge current target (mA, clamped to 50..2000 mA).
    base_charge_current_ma: u16 = 1500,
    /// Nominal charger input current limit ceiling (mA, clamped to 100..3300 mA).
    base_input_current_ma: u16 = 3000,
    /// Step size when shedding/recovering charge current during brownout (mA).
    charge_step_ma: u16 = 250,
    /// Step size when shedding/recovering input current during brownout (mA).
    input_step_ma: u16 = 200,
    /// Minimum VBUS ratio in permille of contracted PDO voltage before brownout.
    vbus_sag_permille: u16 = 900,
    /// Hard VBUS collapse threshold (mV) regardless of PDO.
    vbus_collapse_mv: u16 = 4400,
    /// Critical pack UVLO floor when running on battery without VBUS (mV).
    critical_vbat_uvlo_mv: u16 = 6100,
    /// BQ25798 die warm derating threshold (0.1 C; 850 = 85.0 C).
    die_warm_deci_c: i16 = 850,
    /// BQ25798 die hot threshold forcing charge pause + amp shed (105.0 C).
    die_hot_deci_c: i16 = 1050,
    /// BQ25798 die critical shutdown threshold (120.0 C).
    die_critical_deci_c: i16 = 1200,
    /// Die temperature hysteresis band for exit (0.1 C; 50 = 5.0 C).
    die_hysteresis_deci_c: i16 = 50,
    /// Charge current cap in enclosure/die warm derating (mA).
    warm_charge_cap_ma: u16 = 1000,
    /// Charge current cap in enclosure/die hot derating (mA).
    hot_charge_cap_ma: u16 = 400,
    /// Consecutive brownout steps before requesting PD profile downgrade.
    pd_downgrade_after_steps: u8 = 3,
    /// Minimum interval between brownout shed/recovery steps (ms).
    step_interval_ms: u32 = 500,
    /// Clean dwell required before stepping back up or clearing PD fault HIZ (ms).
    recovery_dwell_ms: u32 = 2000,

    pub fn validate(self: Config) Error!void {
        if (self.charge_step_ma == 0 or self.input_step_ma == 0) return Error.InvalidConfig;
        if (self.vbus_sag_permille < 500 or self.vbus_sag_permille > 990) return Error.InvalidConfig;
        if (self.die_warm_deci_c >= self.die_hot_deci_c or self.die_hot_deci_c >= self.die_critical_deci_c) {
            return Error.InvalidConfig;
        }
        if (self.die_hysteresis_deci_c <= 0 or self.die_hysteresis_deci_c >= (self.die_hot_deci_c - self.die_warm_deci_c)) {
            return Error.InvalidConfig;
        }
        if (self.warm_charge_cap_ma < self.hot_charge_cap_ma) return Error.InvalidConfig;
        if (self.pd_downgrade_after_steps == 0) return Error.InvalidConfig;
        if (self.step_interval_ms == 0 or self.recovery_dwell_ms == 0) return Error.InvalidConfig;
    }
};

pub const StepInput = struct {
    timestamp_ms: u64,
    charger_status: bq25798.Status,
    charger_adc: bq25798.AdcReading,
    charger_faults: bq25798.Faults = .{},
    pd_contract: tps25751s.Contract = .{},
    enclosure_temp_milli_c: i32 = 25_000,
    battery_temp_milli_c: i32 = 25_000,
};

pub const Decision = struct {
    state: FsmState,
    charge_voltage_mv: u16,
    charge_current_ma: u16,
    input_current_ma: u16,
    enable_charge: bool,
    enter_hiz: bool,
    desktop_amp_allowed: bool,
    request_pd_fallback: bool,
    recommended_pd_profile: tps25751s.VoltageProfile,
    thermal_tier: tmp1075.ThermalTier,
    jeita_zone: bq25798.JeitaZone,
    shutdown_required: bool,
};

/// Step down one standard USB-C PD fixed voltage tier on sustained brownout.
pub fn fallbackPdProfile(current: tps25751s.VoltageProfile) tps25751s.VoltageProfile {
    return switch (current) {
        .v20 => .v15,
        .v15 => .v12,
        .v12 => .v9,
        .v9 => .v5,
        .v5, .other, .none => .v5,
    };
}

/// Deterministic brownout and thermal-derating coordinator for BQ25798 + TPS25751S.
pub const BrownoutThermalFsm = struct {
    cfg: Config,
    state: FsmState = .normal,
    jeita: bq25798.JeitaPolicy = .{},
    enclosure_policy: tmp1075.ThermalPolicy = .{ .thresholds = .{} },
    active_charge_ma: u16,
    active_input_ma: u16,
    brownout_steps: u8 = 0,
    die_warm_latched: bool = false,
    die_hot_latched: bool = false,
    critical_latched: bool = false,
    last_timestamp_ms: u64 = 0,
    last_step_ms: u64 = 0,
    healthy_since_ms: ?u64 = null,
    fault_clear_since_ms: ?u64 = null,
    transition_count: u32 = 0,

    pub fn init(cfg: Config) Error!BrownoutThermalFsm {
        try cfg.validate();
        const chg = bq25798.clampChargeCurrentMa(cfg.base_charge_current_ma);
        const inp = bq25798.clampInputCurrentMa(cfg.base_input_current_ma);
        return .{
            .cfg = cfg,
            .active_charge_ma = chg,
            .active_input_ma = inp,
        };
    }

    pub fn currentState(self: BrownoutThermalFsm) FsmState {
        return self.state;
    }

    /// Clear critical shutdown latch only after an explicit boot/operator reset.
    pub fn resetCriticalLatch(self: *BrownoutThermalFsm) void {
        self.critical_latched = false;
        self.die_warm_latched = false;
        self.die_hot_latched = false;
        self.enclosure_policy.clearCriticalLatch();
        self.brownout_steps = 0;
        self.healthy_since_ms = null;
        self.fault_clear_since_ms = null;
        self.state = .normal;
    }

    pub fn step(self: *BrownoutThermalFsm, in: StepInput) Decision {
        const now_ms = if (in.timestamp_ms < self.last_timestamp_ms) self.last_timestamp_ms else in.timestamp_ms;
        self.last_timestamp_ms = now_ms;

        const base_v = bq25798.clampChargeVoltageMv(self.cfg.base_charge_voltage_mv);
        const base_chg = bq25798.clampChargeCurrentMa(self.cfg.base_charge_current_ma);
        const pd_cap_ma = self.effectiveInputCeilingMa(in.pd_contract);

        const enc_tier = self.enclosure_policy.evaluate(in.enclosure_temp_milli_c);
        const jeita_dec = self.jeita.evaluate(in.battery_temp_milli_c, base_v, base_chg);
        self.updateDieLatches(in.charger_adc.tdie_deci_c);

        const vbus_present = in.charger_status.vbus_present or in.charger_adc.vbus_mv >= 3600;
        const uvlo_critical = !vbus_present and in.charger_adc.vbat_mv > 0 and in.charger_adc.vbat_mv < self.cfg.critical_vbat_uvlo_mv;
        const critical_now = self.critical_latched or
            enc_tier == .critical_shutdown or
            in.charger_faults.tshut or
            in.charger_adc.tdie_deci_c >= self.cfg.die_critical_deci_c or
            uvlo_critical;

        if (critical_now) {
            self.critical_latched = true;
            self.setState(.critical_shutdown);
            return .{
                .state = .critical_shutdown,
                .charge_voltage_mv = jeita_dec.effective_voltage_mv,
                .charge_current_ma = 0,
                .input_current_ma = bq25798.safety.min_input_current_ma,
                .enable_charge = false,
                .enter_hiz = true,
                .desktop_amp_allowed = false,
                .request_pd_fallback = false,
                .recommended_pd_profile = .v5,
                .thermal_tier = enc_tier,
                .jeita_zone = jeita_dec.zone,
                .shutdown_required = true,
            };
        }

        const pd_hard_fault = in.pd_contract.faults.wet_port or
            in.pd_contract.faults.vbus_ovp or
            in.pd_contract.faults.overcurrent or
            in.charger_faults.vbus_ovp or
            in.charger_faults.vbat_ovp or
            in.charger_faults.ibus_ocp or
            in.charger_faults.ibat_ocp;

        if (pd_hard_fault) {
            self.fault_clear_since_ms = null;
            self.healthy_since_ms = null;
            self.setState(.pd_fault_hiz);
            const need_hiz = in.pd_contract.faults.wet_port or in.pd_contract.faults.vbus_ovp or in.charger_faults.vbus_ovp;
            return .{
                .state = .pd_fault_hiz,
                .charge_voltage_mv = jeita_dec.effective_voltage_mv,
                .charge_current_ma = 0,
                .input_current_ma = bq25798.safety.min_input_current_ma,
                .enable_charge = false,
                .enter_hiz = need_hiz,
                .desktop_amp_allowed = false,
                .request_pd_fallback = in.pd_contract.faults.overcurrent,
                .recommended_pd_profile = fallbackPdProfile(in.pd_contract.profile),
                .thermal_tier = enc_tier,
                .jeita_zone = jeita_dec.zone,
                .shutdown_required = false,
            };
        }

        if (self.state == .pd_fault_hiz) {
            const clear_since = self.fault_clear_since_ms orelse blk: {
                self.fault_clear_since_ms = now_ms;
                break :blk now_ms;
            };
            if (now_ms -| clear_since < self.cfg.recovery_dwell_ms) {
                return .{
                    .state = .pd_fault_hiz,
                    .charge_voltage_mv = jeita_dec.effective_voltage_mv,
                    .charge_current_ma = 0,
                    .input_current_ma = bq25798.safety.min_input_current_ma,
                    .enable_charge = false,
                    .enter_hiz = false,
                    .desktop_amp_allowed = false,
                    .request_pd_fallback = false,
                    .recommended_pd_profile = in.pd_contract.profile,
                    .thermal_tier = enc_tier,
                    .jeita_zone = jeita_dec.zone,
                    .shutdown_required = false,
                };
            }
            self.fault_clear_since_ms = null;
            self.active_charge_ma = bq25798.safety.min_charge_current_ma;
            self.active_input_ma = @min(pd_cap_ma, bq25798.clampInputCurrentMa(500));
        }

        const vbus_sag = self.isVbusSagging(in.charger_adc.vbus_mv, in.pd_contract, vbus_present);
        const vbus_collapse = vbus_present and in.charger_adc.vbus_mv < self.cfg.vbus_collapse_mv;
        const brownout_active = vbus_present and (in.charger_status.iindpm_active or in.charger_status.vindpm_active or vbus_sag or vbus_collapse);

        if (self.active_input_ma > pd_cap_ma) {
            self.active_input_ma = pd_cap_ma;
        }
        if (self.active_charge_ma > base_chg) {
            self.active_charge_ma = base_chg;
        }

        if (brownout_active) {
            self.healthy_since_ms = null;
            const can_step = (self.brownout_steps == 0) or (now_ms -| self.last_step_ms >= self.cfg.step_interval_ms);
            if (can_step) {
                self.last_step_ms = now_ms;
                self.brownout_steps = self.brownout_steps +| 1;
                if (vbus_collapse) {
                    self.active_charge_ma = bq25798.safety.min_charge_current_ma;
                    self.active_input_ma = bq25798.clampInputCurrentMa(self.active_input_ma -| self.cfg.input_step_ma);
                } else if (self.active_charge_ma > bq25798.safety.min_charge_current_ma) {
                    self.active_charge_ma = bq25798.clampChargeCurrentMa(self.active_charge_ma -| self.cfg.charge_step_ma);
                } else if (self.active_input_ma > bq25798.safety.min_input_current_ma) {
                    self.active_input_ma = bq25798.clampInputCurrentMa(self.active_input_ma -| self.cfg.input_step_ma);
                }
            }
        } else {
            const healthy_since = self.healthy_since_ms orelse blk: {
                self.healthy_since_ms = now_ms;
                break :blk now_ms;
            };
            if (now_ms -| healthy_since >= self.cfg.recovery_dwell_ms and
                now_ms -| self.last_step_ms >= self.cfg.step_interval_ms)
            {
                self.last_step_ms = now_ms;
                if (self.active_input_ma < pd_cap_ma) {
                    self.active_input_ma = @min(pd_cap_ma, bq25798.clampInputCurrentMa(self.active_input_ma +| self.cfg.input_step_ma));
                } else if (self.active_charge_ma < base_chg) {
                    self.active_charge_ma = @min(base_chg, bq25798.clampChargeCurrentMa(self.active_charge_ma +| self.cfg.charge_step_ma));
                } else {
                    self.brownout_steps = 0;
                }
            }
        }

        const thermal_hot = enc_tier == .hot_disable_desktop_amp or self.die_hot_latched;
        const thermal_warm = enc_tier == .warm_throttle or self.die_warm_latched or jeita_dec.zone != .normal;

        var eff_charge_ma: u16 = @min(self.active_charge_ma, jeita_dec.effective_current_ma);
        if (thermal_hot) {
            eff_charge_ma = @min(eff_charge_ma, self.cfg.hot_charge_cap_ma);
        } else if (thermal_warm) {
            eff_charge_ma = @min(eff_charge_ma, self.cfg.warm_charge_cap_ma);
        }

        const allow_charge = vbus_present and jeita_dec.charge_allowed and !vbus_collapse and eff_charge_ma >= bq25798.safety.min_charge_current_ma;
        const req_pd_fallback = brownout_active and self.brownout_steps >= self.cfg.pd_downgrade_after_steps and in.pd_contract.profile != .v5 and in.pd_contract.profile != .none;

        const next_state: FsmState = if (brownout_active or self.brownout_steps > 0)
            .input_brownout_shed
        else if (thermal_hot or thermal_warm)
            .thermal_derate
        else
            .normal;
        self.setState(next_state);

        const desktop_ok = in.pd_contract.desktop_amp_capable and
            self.enclosure_policy.desktopAmpAllowed() and
            !self.die_hot_latched and
            !brownout_active and
            self.brownout_steps == 0;

        return .{
            .state = next_state,
            .charge_voltage_mv = jeita_dec.effective_voltage_mv,
            .charge_current_ma = if (allow_charge) bq25798.clampChargeCurrentMa(eff_charge_ma) else 0,
            .input_current_ma = bq25798.clampInputCurrentMa(@min(self.active_input_ma, pd_cap_ma)),
            .enable_charge = allow_charge,
            .enter_hiz = false,
            .desktop_amp_allowed = desktop_ok,
            .request_pd_fallback = req_pd_fallback,
            .recommended_pd_profile = if (req_pd_fallback) fallbackPdProfile(in.pd_contract.profile) else in.pd_contract.profile,
            .thermal_tier = enc_tier,
            .jeita_zone = jeita_dec.zone,
            .shutdown_required = false,
        };
    }

    /// Apply a computed `Decision` directly to a `BQ25798` charger driver.
    pub fn applyToCharger(charger: bq25798.Bq25798, decision: Decision) bq25798.Error!void {
        if (decision.enter_hiz) {
            try charger.setChargeEnabled(false);
            try charger.setHizSuspend(true);
            return;
        }
        try charger.setHizSuspend(false);
        _ = try charger.setInputCurrentLimitMa(decision.input_current_ma);
        _ = try charger.setChargeVoltageMv(decision.charge_voltage_mv);
        if (decision.enable_charge and decision.charge_current_ma > 0) {
            _ = try charger.setChargeCurrentMa(decision.charge_current_ma);
            try charger.setChargeEnabled(true);
        } else {
            try charger.setChargeEnabled(false);
        }
    }

    fn effectiveInputCeilingMa(self: BrownoutThermalFsm, ct: tps25751s.Contract) u16 {
        const base = bq25798.clampInputCurrentMa(self.cfg.base_input_current_ma);
        if (ct.pd_active and ct.role == .sink and ct.current_ma >= bq25798.safety.min_input_current_ma) {
            return @min(base, bq25798.clampInputCurrentMa(ct.current_ma));
        }
        return base;
    }

    fn isVbusSagging(self: BrownoutThermalFsm, vbus_mv: u16, ct: tps25751s.Contract, vbus_present: bool) bool {
        if (!vbus_present or vbus_mv == 0) return false;
        if (ct.pd_active and ct.role == .sink and ct.voltage_mv >= 5000) {
            const floor_mv: u32 = (@as(u32, ct.voltage_mv) * self.cfg.vbus_sag_permille) / 1000;
            return vbus_mv < floor_mv;
        }
        return vbus_mv < self.cfg.vbus_collapse_mv;
    }

    fn updateDieLatches(self: *BrownoutThermalFsm, tdie_deci_c: i16) void {
        const h = self.cfg.die_hysteresis_deci_c;
        if (tdie_deci_c >= self.cfg.die_hot_deci_c) {
            self.die_hot_latched = true;
            self.die_warm_latched = true;
        } else if (self.die_hot_latched and tdie_deci_c <= self.cfg.die_hot_deci_c - h) {
            self.die_hot_latched = false;
        }

        if (tdie_deci_c >= self.cfg.die_warm_deci_c) {
            self.die_warm_latched = true;
        } else if (self.die_warm_latched and !self.die_hot_latched and tdie_deci_c <= self.cfg.die_warm_deci_c - h) {
            self.die_warm_latched = false;
        }
    }

    fn setState(self: *BrownoutThermalFsm, next: FsmState) void {
        if (self.state != next) {
            self.state = next;
            self.transition_count +|= 1;
        }
    }
};

fn nominalContract20v3a() tps25751s.Contract {
    return .{
        .mode = .app,
        .attached = true,
        .role = .sink,
        .pd_active = true,
        .voltage_mv = 20_000,
        .current_ma = 3000,
        .power_mw = 60_000,
        .profile = .v20,
        .desktop_amp_capable = true,
    };
}

fn nominalStatus() bq25798.Status {
    return .{
        .iindpm_active = false,
        .vindpm_active = false,
        .watchdog_expired = false,
        .power_good = true,
        .ac2_present = false,
        .ac1_present = true,
        .vbus_present = true,
        .charge_state = .fast_cc,
        .vbus_type = .usb_cdp,
    };
}

test "brownout_thermal_fsm: sheds charge before input, requests PD fallback, and recovers after dwell" {
    var fsm = try BrownoutThermalFsm.init(.{
        .base_charge_current_ma = 1000,
        .base_input_current_ma = 3000,
        .charge_step_ma = 500,
        .input_step_ma = 500,
        .pd_downgrade_after_steps = 3,
        .step_interval_ms = 500,
        .recovery_dwell_ms = 2000,
    });

    const d0 = fsm.step(.{
        .timestamp_ms = 1000,
        .charger_status = nominalStatus(),
        .charger_adc = .{ .ibus_ma = 1200, .ibat_ma = 1000, .vbus_mv = 20_000, .vbat_mv = 7600, .vsys_mv = 7700, .tdie_deci_c = 400 },
        .pd_contract = nominalContract20v3a(),
    });
    try std.testing.expectEqual(FsmState.normal, d0.state);
    try std.testing.expect(d0.desktop_amp_allowed);
    try std.testing.expectEqual(@as(u16, 1000), d0.charge_current_ma);

    var sag_status = nominalStatus();
    sag_status.vindpm_active = true;

    const d1 = fsm.step(.{
        .timestamp_ms = 2000,
        .charger_status = sag_status,
        .charger_adc = .{ .ibus_ma = 1200, .ibat_ma = 1000, .vbus_mv = 17_500, .vbat_mv = 7600, .vsys_mv = 7700, .tdie_deci_c = 450 },
        .pd_contract = nominalContract20v3a(),
    });
    try std.testing.expectEqual(FsmState.input_brownout_shed, d1.state);
    try std.testing.expect(!d1.desktop_amp_allowed);
    try std.testing.expectEqual(@as(u16, 500), d1.charge_current_ma);
    try std.testing.expectEqual(@as(u16, 3000), d1.input_current_ma);
    try std.testing.expect(!d1.request_pd_fallback);

    const d2 = fsm.step(.{
        .timestamp_ms = 2600,
        .charger_status = sag_status,
        .charger_adc = .{ .ibus_ma = 1200, .ibat_ma = 1000, .vbus_mv = 17_500, .vbat_mv = 7600, .vsys_mv = 7700, .tdie_deci_c = 450 },
        .pd_contract = nominalContract20v3a(),
    });
    try std.testing.expectEqual(@as(u16, 50), d2.charge_current_ma);
    try std.testing.expectEqual(@as(u16, 3000), d2.input_current_ma);

    const d3 = fsm.step(.{
        .timestamp_ms = 3200,
        .charger_status = sag_status,
        .charger_adc = .{ .ibus_ma = 1200, .ibat_ma = 1000, .vbus_mv = 17_500, .vbat_mv = 7600, .vsys_mv = 7700, .tdie_deci_c = 450 },
        .pd_contract = nominalContract20v3a(),
    });
    try std.testing.expectEqual(@as(u16, 2500), d3.input_current_ma);
    try std.testing.expect(d3.request_pd_fallback);
    try std.testing.expectEqual(tps25751s.VoltageProfile.v15, d3.recommended_pd_profile);

    const d4 = fsm.step(.{
        .timestamp_ms = 4000,
        .charger_status = nominalStatus(),
        .charger_adc = .{ .ibus_ma = 1200, .ibat_ma = 1000, .vbus_mv = 20_000, .vbat_mv = 7600, .vsys_mv = 7700, .tdie_deci_c = 400 },
        .pd_contract = nominalContract20v3a(),
    });
    try std.testing.expectEqual(@as(u16, 2500), d4.input_current_ma);

    const d5 = fsm.step(.{
        .timestamp_ms = 6500,
        .charger_status = nominalStatus(),
        .charger_adc = .{ .ibus_ma = 1200, .ibat_ma = 1000, .vbus_mv = 20_000, .vbat_mv = 7600, .vsys_mv = 7700, .tdie_deci_c = 400 },
        .pd_contract = nominalContract20v3a(),
    });
    try std.testing.expectEqual(@as(u16, 3000), d5.input_current_ma);
}

test "brownout_thermal_fsm: PD wet-port enters HIZ and requires clear dwell; die/enclosure critical latches shutdown" {
    var fsm = try BrownoutThermalFsm.init(.{});

    var wet_ct = nominalContract20v3a();
    wet_ct.faults.wet_port = true;
    wet_ct.desktop_amp_capable = false;

    const d_wet = fsm.step(.{
        .timestamp_ms = 1000,
        .charger_status = nominalStatus(),
        .charger_adc = .{ .ibus_ma = 1200, .ibat_ma = 1000, .vbus_mv = 5000, .vbat_mv = 7600, .vsys_mv = 7700, .tdie_deci_c = 350 },
        .pd_contract = wet_ct,
    });
    try std.testing.expectEqual(FsmState.pd_fault_hiz, d_wet.state);
    try std.testing.expect(d_wet.enter_hiz);
    try std.testing.expect(!d_wet.enable_charge);

    var i2c_mock = mock.MockI2c{};
    const dev = i2c_mock.addDevice(bq25798.default_addr);
    dev.setReg8(bq25798.reg.charger_control_0, 0x20);
    var ce_pin = mock.MockGpio{ .level = .low };
    const chg = bq25798.Bq25798.init(i2c_mock.interface(), bq25798.default_addr, ce_pin.interface());
    try BrownoutThermalFsm.applyToCharger(chg, d_wet);
    try std.testing.expect((dev.regs[bq25798.reg.charger_control_0] & (1 << 2)) != 0);
    try std.testing.expectEqual(bus.GpioLevel.high, ce_pin.level);

    const d_hold = fsm.step(.{
        .timestamp_ms = 2000,
        .charger_status = nominalStatus(),
        .charger_adc = .{ .ibus_ma = 1200, .ibat_ma = 1000, .vbus_mv = 20_000, .vbat_mv = 7600, .vsys_mv = 7700, .tdie_deci_c = 350 },
        .pd_contract = nominalContract20v3a(),
    });
    try std.testing.expectEqual(FsmState.pd_fault_hiz, d_hold.state);

    const d_rec = fsm.step(.{
        .timestamp_ms = 4500,
        .charger_status = nominalStatus(),
        .charger_adc = .{ .ibus_ma = 1200, .ibat_ma = 1000, .vbus_mv = 20_000, .vbat_mv = 7600, .vsys_mv = 7700, .tdie_deci_c = 350 },
        .pd_contract = nominalContract20v3a(),
    });
    try std.testing.expectEqual(FsmState.normal, d_rec.state);

    const d_crit = fsm.step(.{
        .timestamp_ms = 5000,
        .charger_status = nominalStatus(),
        .charger_adc = .{ .ibus_ma = 1200, .ibat_ma = 1000, .vbus_mv = 20_000, .vbat_mv = 7600, .vsys_mv = 7700, .tdie_deci_c = 1210 },
        .pd_contract = nominalContract20v3a(),
    });
    try std.testing.expectEqual(FsmState.critical_shutdown, d_crit.state);
    try std.testing.expect(d_crit.shutdown_required);

    const d_still_crit = fsm.step(.{
        .timestamp_ms = 9000,
        .charger_status = nominalStatus(),
        .charger_adc = .{ .ibus_ma = 1200, .ibat_ma = 1000, .vbus_mv = 20_000, .vbat_mv = 7600, .vsys_mv = 7700, .tdie_deci_c = 300 },
        .pd_contract = nominalContract20v3a(),
    });
    try std.testing.expectEqual(FsmState.critical_shutdown, d_still_crit.state);

    fsm.resetCriticalLatch();
    try std.testing.expectEqual(FsmState.normal, fsm.currentState());
}

test "brownout_thermal_fsm: thermal derate caps charge current with die hysteresis and rejects invalid config" {
    try std.testing.expectError(Error.InvalidConfig, BrownoutThermalFsm.init(.{ .charge_step_ma = 0 }));
    try std.testing.expectError(Error.InvalidConfig, BrownoutThermalFsm.init(.{ .die_warm_deci_c = 1100, .die_hot_deci_c = 1050 }));

    var fsm = try BrownoutThermalFsm.init(.{
        .base_charge_current_ma = 1800,
        .warm_charge_cap_ma = 900,
        .hot_charge_cap_ma = 350,
    });

    const d_warm = fsm.step(.{
        .timestamp_ms = 1000,
        .charger_status = nominalStatus(),
        .charger_adc = .{ .ibus_ma = 1200, .ibat_ma = 1000, .vbus_mv = 20_000, .vbat_mv = 7600, .vsys_mv = 7700, .tdie_deci_c = 860 },
        .pd_contract = nominalContract20v3a(),
    });
    try std.testing.expectEqual(FsmState.thermal_derate, d_warm.state);
    try std.testing.expectEqual(@as(u16, 900), d_warm.charge_current_ma);
    try std.testing.expect(d_warm.desktop_amp_allowed);

    const d_hot = fsm.step(.{
        .timestamp_ms = 2000,
        .charger_status = nominalStatus(),
        .charger_adc = .{ .ibus_ma = 1200, .ibat_ma = 1000, .vbus_mv = 20_000, .vbat_mv = 7600, .vsys_mv = 7700, .tdie_deci_c = 1060 },
        .pd_contract = nominalContract20v3a(),
    });
    try std.testing.expectEqual(FsmState.thermal_derate, d_hot.state);
    try std.testing.expectEqual(@as(u16, 350), d_hot.charge_current_ma);
    try std.testing.expect(!d_hot.desktop_amp_allowed);

    const d_cool = fsm.step(.{
        .timestamp_ms = 3000,
        .charger_status = nominalStatus(),
        .charger_adc = .{ .ibus_ma = 1200, .ibat_ma = 1000, .vbus_mv = 20_000, .vbat_mv = 7600, .vsys_mv = 7700, .tdie_deci_c = 790 },
        .pd_contract = nominalContract20v3a(),
    });
    try std.testing.expectEqual(FsmState.normal, d_cool.state);
    try std.testing.expect(d_cool.desktop_amp_allowed);
    try std.testing.expectEqual(@as(u16, 1800), d_cool.charge_current_ma);
}

test "BrownoutThermalFsm handles backward non-monotonic timestamps without unsigned underflow" {
    var fsm = try BrownoutThermalFsm.init(.{});
    var in = StepInput{
        .timestamp_ms = 10_000,
        .charger_status = nominalStatus(),
        .charger_adc = .{ .ibus_ma = 1200, .ibat_ma = 1000, .vbus_mv = 20_000, .vbat_mv = 7600, .vsys_mv = 7700, .tdie_deci_c = 400 },
        .pd_contract = nominalContract20v3a(),
    };
    in.pd_contract.faults.overcurrent = true;
    _ = fsm.step(in);
    in.pd_contract.faults.overcurrent = false;
    in.timestamp_ms = 10_500;
    _ = fsm.step(in);
    in.timestamp_ms = 5_000;
    const d_back = fsm.step(in);
    try std.testing.expectEqual(FsmState.pd_fault_hiz, d_back.state);
    in.timestamp_ms = 20_000;
    _ = fsm.step(in);
    in.charger_status.iindpm_active = true;
    in.timestamp_ms = 21_000;
    _ = fsm.step(in);
    in.timestamp_ms = 15_000;
    _ = fsm.step(in);
    in.charger_status.iindpm_active = false;
    in.timestamp_ms = 22_000;
    _ = fsm.step(in);
    in.timestamp_ms = 10_000;
    _ = fsm.step(in);
}
