//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! TI BQ25798 2S buck-boost battery charger I2C driver (7-bit address `0x6B`).
//! Enforces strict 2S LiPo/Li-Ion voltage and current safety clamps aligned
//! with the 2S1P 3500 mAh pack specification (`6.0-8.4 V`, `<= 2.0 A` charge,
//! `<= 3.3 A` input), charge enable/HIZ suspend, ADC telemetry decode,
//! watchdog/fault recovery, JEITA/NTC temperature derating, and IINDPM/VINDPM
//! adapter brownout recovery.

const std = @import("std");
const bus = @import("bus.zig");
const mock = @import("mock.zig");

pub const default_addr: u7 = 0x6B;

/// Absolute 2S LiPo safety clamp bounds.
pub const safety = struct {
    pub const min_vsys_min_mv: u16 = 6000;
    pub const max_vsys_min_mv: u16 = 8000;
    pub const min_charge_voltage_mv: u16 = 6000;
    pub const max_charge_voltage_mv: u16 = 8400;
    pub const longevity_charge_voltage_mv: u16 = 8200;
    pub const min_charge_current_ma: u16 = 50;
    pub const max_charge_current_ma: u16 = 2000;
    pub const min_input_current_ma: u16 = 100;
    pub const max_input_current_ma: u16 = 3300;
    pub const min_input_voltage_mv: u16 = 3600;
    pub const max_input_voltage_mv: u16 = 22000;
    pub const min_term_current_ma: u16 = 40;
    pub const max_term_current_ma: u16 = 1000;
};

/// TI BQ25798 register addresses.
pub const reg = struct {
    pub const vsys_min: u8 = 0x00;
    pub const charge_voltage_limit: u8 = 0x01;
    pub const charge_current_limit: u8 = 0x03;
    pub const input_voltage_limit: u8 = 0x05;
    pub const input_current_limit: u8 = 0x06;
    pub const termination_control: u8 = 0x09;
    pub const recharge_control: u8 = 0x0A;
    pub const charger_control_0: u8 = 0x0F;
    pub const charger_control_1: u8 = 0x10;
    pub const charger_status_0: u8 = 0x1B;
    pub const charger_status_1: u8 = 0x1C;
    pub const fault_status_0: u8 = 0x20;
    pub const fault_status_1: u8 = 0x21;
    pub const fault_flag_0: u8 = 0x26;
    pub const fault_flag_1: u8 = 0x27;
    pub const adc_control: u8 = 0x2E;
    pub const ibus_adc: u8 = 0x31;
    pub const ibat_adc: u8 = 0x33;
    pub const vbus_adc: u8 = 0x35;
    pub const vbat_adc: u8 = 0x3B;
    pub const vsys_adc: u8 = 0x3D;
    pub const tdie_adc: u8 = 0x41;
    pub const part_info: u8 = 0x48;
};

pub const part_number_bq25798: u3 = 0b011;
const cell_count_2s_bits: u8 = 0b01 << 6;
const cell_count_mask: u8 = 0b11 << 6;

const ctrl0_en_chg: u8 = 1 << 5;
const ctrl0_en_hiz: u8 = 1 << 2;
const ctrl0_en_term: u8 = 1 << 1;

const ctrl1_wd_rst: u8 = 1 << 3;
const ctrl1_watchdog_mask: u8 = 0x07;

const adc_ctrl_en: u8 = 1 << 7;

pub const Error = bus.BusError || bus.GpioError || error{
    UnexpectedPartId,
};

pub const WatchdogTimeout = enum(u3) {
    disabled = 0,
    s0_5 = 1,
    s1 = 2,
    s2 = 3,
    s20 = 4,
    s40 = 5,
    s80 = 6,
    s160 = 7,
};

pub const ChargeState = enum(u3) {
    not_charging = 0,
    trickle = 1,
    precharge = 2,
    fast_cc = 3,
    taper_cv = 4,
    reserved = 5,
    top_off = 6,
    terminated = 7,
};

pub const VbusType = enum(u4) {
    none = 0,
    usb_sdp = 1,
    usb_cdp = 2,
    usb_dcp = 3,
    hvdcp = 4,
    unknown_adapter = 5,
    non_standard = 6,
    otg = 7,
    not_qualified = 8,
    direct_vbus = 11,
    backup = 12,
    _,
};

pub const Config = struct {
    charge_voltage_mv: u16 = safety.max_charge_voltage_mv,
    charge_current_ma: u16 = 1500,
    input_current_ma: u16 = 3000,
    vsys_min_mv: u16 = safety.min_vsys_min_mv,
    input_voltage_mv: u16 = 4500,
    term_current_ma: u16 = 200,
    watchdog: WatchdogTimeout = .s40,
    enable_adc: bool = true,
    enable_termination: bool = true,
    enable_charge: bool = false,
};

pub const Status = struct {
    iindpm_active: bool,
    vindpm_active: bool,
    watchdog_expired: bool,
    power_good: bool,
    ac2_present: bool,
    ac1_present: bool,
    vbus_present: bool,
    charge_state: ChargeState,
    vbus_type: VbusType,
};

pub const Faults = struct {
    ibat_reg: bool = false,
    vbus_ovp: bool = false,
    vbat_ovp: bool = false,
    ibus_ocp: bool = false,
    ibat_ocp: bool = false,
    conv_ocp: bool = false,
    vac2_ovp: bool = false,
    vac1_ovp: bool = false,
    vsys_short: bool = false,
    vsys_ovp: bool = false,
    otg_ovp: bool = false,
    otg_uvp: bool = false,
    tshut: bool = false,

    pub fn any(self: Faults) bool {
        return self.ibat_reg or self.vbus_ovp or self.vbat_ovp or
            self.ibus_ocp or self.ibat_ocp or self.conv_ocp or
            self.vac2_ovp or self.vac1_ovp or self.vsys_short or
            self.vsys_ovp or self.otg_ovp or self.otg_uvp or self.tshut;
    }

    /// Faults that require immediate charge suspension for 2S pack safety.
    pub fn isCritical(self: Faults) bool {
        return self.vbus_ovp or self.vbat_ovp or self.ibus_ocp or
            self.ibat_ocp or self.conv_ocp or self.vsys_short or
            self.vsys_ovp or self.tshut;
    }

    pub fn decode(f0: u8, f1: u8) Faults {
        return .{
            .ibat_reg = (f0 & (1 << 7)) != 0,
            .vbus_ovp = (f0 & (1 << 6)) != 0,
            .vbat_ovp = (f0 & (1 << 5)) != 0,
            .ibus_ocp = (f0 & (1 << 4)) != 0,
            .ibat_ocp = (f0 & (1 << 3)) != 0,
            .conv_ocp = (f0 & (1 << 2)) != 0,
            .vac2_ovp = (f0 & (1 << 1)) != 0,
            .vac1_ovp = (f0 & (1 << 0)) != 0,
            .vsys_short = (f1 & (1 << 7)) != 0,
            .vsys_ovp = (f1 & (1 << 6)) != 0,
            .otg_ovp = (f1 & (1 << 5)) != 0,
            .otg_uvp = (f1 & (1 << 4)) != 0,
            .tshut = (f1 & (1 << 2)) != 0,
        };
    }
};

pub const AdcReading = struct {
    ibus_ma: i16,
    ibat_ma: i16,
    vbus_mv: u16,
    vbat_mv: u16,
    vsys_mv: u16,
    /// Die temperature in 0.1 degC units (`0.5 degC/LSB` -> `raw * 5`).
    tdie_deci_c: i16,
};

pub const WatchdogAction = enum {
    healthy,
    watchdog_reloaded,
    fault_charge_suspended,
};

/// JEITA/NTC temperature zones for the 2S LiPo pack (`0..45 degC` charge window).
pub const JeitaZone = enum(u8) {
    cold_inhibit = 0,
    cool_derate = 1,
    normal = 2,
    warm_derate = 3,
    hot_inhibit = 4,
};

pub const JeitaDecision = struct {
    zone: JeitaZone,
    charge_allowed: bool,
    effective_voltage_mv: u16,
    effective_current_ma: u16,
};

pub const JeitaPolicy = struct {
    cold_cutoff_mc: i32 = 0,
    cool_threshold_mc: i32 = 10_000,
    warm_threshold_mc: i32 = 40_000,
    hot_cutoff_mc: i32 = 45_000,
    hysteresis_mc: i32 = 2_000,
    warm_voltage_cap_mv: u16 = safety.longevity_charge_voltage_mv,
    cool_current_cap_ma: u16 = 700,
    warm_current_cap_ma: u16 = 1000,
    zone: JeitaZone = .normal,

    pub fn evaluate(self: *JeitaPolicy, temp_milli_c: i32, base_voltage_mv: u16, base_current_ma: u16) JeitaDecision {
        const next_zone: JeitaZone = switch (self.zone) {
            .cold_inhibit => if (temp_milli_c >= self.cold_cutoff_mc + self.hysteresis_mc)
                self.classifyRaw(temp_milli_c)
            else
                .cold_inhibit,
            .hot_inhibit => if (temp_milli_c <= self.hot_cutoff_mc - self.hysteresis_mc)
                self.classifyRaw(temp_milli_c)
            else
                .hot_inhibit,
            .cool_derate => if (temp_milli_c < self.cold_cutoff_mc)
                .cold_inhibit
            else if (temp_milli_c >= self.cool_threshold_mc + self.hysteresis_mc)
                self.classifyRaw(temp_milli_c)
            else
                .cool_derate,
            .warm_derate => if (temp_milli_c > self.hot_cutoff_mc)
                .hot_inhibit
            else if (temp_milli_c <= self.warm_threshold_mc - self.hysteresis_mc)
                self.classifyRaw(temp_milli_c)
            else
                .warm_derate,
            .normal => self.classifyRaw(temp_milli_c),
        };
        self.zone = next_zone;

        const safe_v = clampChargeVoltageMv(base_voltage_mv);
        const safe_i = clampChargeCurrentMa(base_current_ma);
        return switch (next_zone) {
            .cold_inhibit, .hot_inhibit => .{
                .zone = next_zone,
                .charge_allowed = false,
                .effective_voltage_mv = safe_v,
                .effective_current_ma = 0,
            },
            .cool_derate => .{
                .zone = .cool_derate,
                .charge_allowed = true,
                .effective_voltage_mv = safe_v,
                .effective_current_ma = clampChargeCurrentMa(@min(safe_i / 2, self.cool_current_cap_ma)),
            },
            .normal => .{
                .zone = .normal,
                .charge_allowed = true,
                .effective_voltage_mv = safe_v,
                .effective_current_ma = safe_i,
            },
            .warm_derate => .{
                .zone = .warm_derate,
                .charge_allowed = true,
                .effective_voltage_mv = clampChargeVoltageMv(@min(safe_v, self.warm_voltage_cap_mv)),
                .effective_current_ma = clampChargeCurrentMa(@min(safe_i / 2, self.warm_current_cap_ma)),
            },
        };
    }

    fn classifyRaw(self: JeitaPolicy, temp_milli_c: i32) JeitaZone {
        if (temp_milli_c < self.cold_cutoff_mc) return .cold_inhibit;
        if (temp_milli_c > self.hot_cutoff_mc) return .hot_inhibit;
        if (temp_milli_c < self.cool_threshold_mc) return .cool_derate;
        if (temp_milli_c >= self.warm_threshold_mc) return .warm_derate;
        return .normal;
    }
};

pub const BrownoutAction = enum {
    nominal,
    shed_charge_current,
    shed_input_current,
    suspended_charge_for_collapse,
    recovered_step_up,
};

/// Adaptive IINDPM/VINDPM brownout controller matching the Rev 1.1 shed order
/// (shed battery charge current first before throttling input current).
pub const BrownoutController = struct {
    target_charge_ma: u16 = 1500,
    target_input_ma: u16 = 3000,
    active_charge_ma: u16 = 1500,
    active_input_ma: u16 = 3000,
    charge_step_ma: u16 = 250,
    input_step_ma: u16 = 200,
    vbus_collapse_mv: u16 = 4400,
    recovery_healthy_ticks: u16 = 3,
    healthy_streak: u16 = 0,
    charge_shed_suspended: bool = false,

    pub fn init(target_charge_ma: u16, target_input_ma: u16) BrownoutController {
        const chg = clampChargeCurrentMa(target_charge_ma);
        const inp = clampInputCurrentMa(target_input_ma);
        return .{
            .target_charge_ma = chg,
            .target_input_ma = inp,
            .active_charge_ma = chg,
            .active_input_ma = inp,
        };
    }
};

pub fn clampChargeVoltageMv(mv: u16) u16 {
    const bounded = std.math.clamp(mv, safety.min_charge_voltage_mv, safety.max_charge_voltage_mv);
    return (bounded / 10) * 10;
}

pub fn clampChargeCurrentMa(ma: u16) u16 {
    const bounded = std.math.clamp(ma, safety.min_charge_current_ma, safety.max_charge_current_ma);
    return (bounded / 10) * 10;
}

pub fn clampInputCurrentMa(ma: u16) u16 {
    const bounded = std.math.clamp(ma, safety.min_input_current_ma, safety.max_input_current_ma);
    return (bounded / 10) * 10;
}

pub fn clampVsysMinMv(mv: u16) u16 {
    const bounded = std.math.clamp(mv, safety.min_vsys_min_mv, safety.max_vsys_min_mv);
    const offset = bounded - 2500;
    return 2500 + (offset / 250) * 250;
}

pub fn clampInputVoltageMv(mv: u16) u16 {
    const bounded = std.math.clamp(mv, safety.min_input_voltage_mv, safety.max_input_voltage_mv);
    return (bounded / 100) * 100;
}

pub fn clampTermCurrentMa(ma: u16) u16 {
    const bounded = std.math.clamp(ma, safety.min_term_current_ma, safety.max_term_current_ma);
    return (bounded / 40) * 40;
}

pub const Bq25798 = struct {
    i2c: bus.I2cBus,
    addr: u7 = default_addr,
    ce_n: ?bus.GpioPin = null,

    pub fn init(i2c: bus.I2cBus, addr: u7, ce_n: ?bus.GpioPin) Bq25798 {
        return .{
            .i2c = i2c,
            .addr = addr,
            .ce_n = ce_n,
        };
    }

    pub fn verifyPartId(self: Bq25798) Error!u3 {
        const raw = try self.i2c.readReg8(self.addr, reg.part_info);
        const pn: u3 = @truncate(raw >> 3);
        if (pn != part_number_bq25798) return Error.UnexpectedPartId;
        return @truncate(raw & 0x07);
    }

    pub fn configure(self: Bq25798, cfg: Config) Error!void {
        _ = try self.i2c.updateReg8(self.addr, reg.recharge_control, cell_count_mask, cell_count_2s_bits);
        _ = try self.setVsysMinMv(cfg.vsys_min_mv);
        _ = try self.setChargeVoltageMv(cfg.charge_voltage_mv);
        _ = try self.setChargeCurrentMa(cfg.charge_current_ma);
        _ = try self.setInputVoltageLimitMv(cfg.input_voltage_mv);
        _ = try self.setInputCurrentLimitMa(cfg.input_current_ma);
        _ = try self.setTerminationCurrentMa(cfg.term_current_ma);
        try self.setTerminationEnabled(cfg.enable_termination);
        try self.setWatchdog(cfg.watchdog);
        try self.setAdcEnabled(cfg.enable_adc);
        try self.setChargeEnabled(cfg.enable_charge);
    }

    pub fn setVsysMinMv(self: Bq25798, mv: u16) Error!u16 {
        const clamped = clampVsysMinMv(mv);
        const code: u8 = @intCast((clamped - 2500) / 250);
        try self.i2c.writeReg8(self.addr, reg.vsys_min, code & 0x3F);
        return clamped;
    }

    pub fn setChargeVoltageMv(self: Bq25798, mv: u16) Error!u16 {
        const clamped = clampChargeVoltageMv(mv);
        const code: u16 = (clamped / 10) & 0x07FF;
        try self.i2c.writeReg16Be(self.addr, reg.charge_voltage_limit, code);
        return clamped;
    }

    pub fn setChargeCurrentMa(self: Bq25798, ma: u16) Error!u16 {
        const clamped = clampChargeCurrentMa(ma);
        const code: u16 = (clamped / 10) & 0x01FF;
        try self.i2c.writeReg16Be(self.addr, reg.charge_current_limit, code);
        return clamped;
    }

    pub fn setInputVoltageLimitMv(self: Bq25798, mv: u16) Error!u16 {
        const clamped = clampInputVoltageMv(mv);
        const code: u8 = @intCast(clamped / 100);
        try self.i2c.writeReg8(self.addr, reg.input_voltage_limit, code);
        return clamped;
    }

    pub fn setInputCurrentLimitMa(self: Bq25798, ma: u16) Error!u16 {
        const clamped = clampInputCurrentMa(ma);
        const code: u16 = (clamped / 10) & 0x01FF;
        try self.i2c.writeReg16Be(self.addr, reg.input_current_limit, code);
        return clamped;
    }

    pub fn setTerminationCurrentMa(self: Bq25798, ma: u16) Error!u16 {
        const clamped = clampTermCurrentMa(ma);
        const code: u8 = @intCast((clamped / 40) & 0x1F);
        _ = try self.i2c.updateReg8(self.addr, reg.termination_control, 0x1F, code);
        return clamped;
    }

    pub fn setTerminationEnabled(self: Bq25798, enabled: bool) Error!void {
        _ = try self.i2c.updateReg8(
            self.addr,
            reg.charger_control_0,
            ctrl0_en_term,
            if (enabled) ctrl0_en_term else 0,
        );
    }

    /// Enable or suspend charging via both `EN_CHG` and optional active-low `CE#` GPIO.
    pub fn setChargeEnabled(self: Bq25798, enabled: bool) Error!void {
        if (!enabled) {
            if (self.ce_n) |pin| try pin.write(.high);
            _ = try self.i2c.updateReg8(self.addr, reg.charger_control_0, ctrl0_en_chg, 0);
            return;
        }
        _ = try self.i2c.updateReg8(self.addr, reg.charger_control_0, ctrl0_en_hiz, ctrl0_en_chg);
        if (self.ce_n) |pin| try pin.write(.low);
    }

    /// Enter or exit high-impedance (HIZ) input suspend mode. Entering HIZ also disables charge.
    pub fn setHizSuspend(self: Bq25798, enter_hiz: bool) Error!void {
        if (enter_hiz) {
            if (self.ce_n) |pin| try pin.write(.high);
            _ = try self.i2c.updateReg8(
                self.addr,
                reg.charger_control_0,
                ctrl0_en_chg,
                ctrl0_en_hiz,
            );
            return;
        }
        _ = try self.i2c.updateReg8(self.addr, reg.charger_control_0, ctrl0_en_hiz, 0);
    }

    pub fn setWatchdog(self: Bq25798, timeout: WatchdogTimeout) Error!void {
        _ = try self.i2c.updateReg8(
            self.addr,
            reg.charger_control_1,
            ctrl1_watchdog_mask,
            @backingInt(timeout),
        );
    }

    pub fn kickWatchdog(self: Bq25798) Error!void {
        _ = try self.i2c.updateReg8(self.addr, reg.charger_control_1, 0, ctrl1_wd_rst);
    }

    pub fn setAdcEnabled(self: Bq25798, enabled: bool) Error!void {
        _ = try self.i2c.updateReg8(
            self.addr,
            reg.adc_control,
            adc_ctrl_en,
            if (enabled) adc_ctrl_en else 0,
        );
    }

    pub fn readStatus(self: Bq25798) Error!Status {
        const s0 = try self.i2c.readReg8(self.addr, reg.charger_status_0);
        const s1 = try self.i2c.readReg8(self.addr, reg.charger_status_1);
        return .{
            .iindpm_active = (s0 & (1 << 7)) != 0,
            .vindpm_active = (s0 & (1 << 6)) != 0,
            .watchdog_expired = (s0 & (1 << 5)) != 0,
            .power_good = (s0 & (1 << 3)) != 0,
            .ac2_present = (s0 & (1 << 2)) != 0,
            .ac1_present = (s0 & (1 << 1)) != 0,
            .vbus_present = (s0 & (1 << 0)) != 0,
            .charge_state = @fromBackingInt(@intCast(@as(u3, @truncate(s1 >> 5)))),
            .vbus_type = @fromBackingInt(@intCast(@as(u4, @truncate((s1 >> 1) & 0x0F)))),
        };
    }

    pub fn readLiveFaults(self: Bq25798) Error!Faults {
        const f0 = try self.i2c.readReg8(self.addr, reg.fault_status_0);
        const f1 = try self.i2c.readReg8(self.addr, reg.fault_status_1);
        return Faults.decode(f0, f1);
    }

    pub fn readAndClearFaultFlags(self: Bq25798) Error!Faults {
        const f0 = try self.i2c.readReg8(self.addr, reg.fault_flag_0);
        const f1 = try self.i2c.readReg8(self.addr, reg.fault_flag_1);
        return Faults.decode(f0, f1);
    }

    pub fn readAdc(self: Bq25798) Error!AdcReading {
        const ibus_raw = try self.i2c.readReg16Be(self.addr, reg.ibus_adc);
        const ibat_raw = try self.i2c.readReg16Be(self.addr, reg.ibat_adc);
        const vbus_raw = try self.i2c.readReg16Be(self.addr, reg.vbus_adc);
        const vbat_raw = try self.i2c.readReg16Be(self.addr, reg.vbat_adc);
        const vsys_raw = try self.i2c.readReg16Be(self.addr, reg.vsys_adc);
        const tdie_raw = try self.i2c.readReg16Be(self.addr, reg.tdie_adc);
        const tdie_half_c: i16 = @bitCast(tdie_raw);
        return .{
            .ibus_ma = @bitCast(ibus_raw),
            .ibat_ma = @bitCast(ibat_raw),
            .vbus_mv = vbus_raw,
            .vbat_mv = vbat_raw,
            .vsys_mv = vsys_raw,
            .tdie_deci_c = tdie_half_c *| 5,
        };
    }

    /// Periodic supervisor: suspends charging on any critical fault; reloads 2S
    /// limits and kicks the watchdog if it expired.
    pub fn serviceWatchdogAndFaults(self: Bq25798, cfg: Config) Error!WatchdogAction {
        const live_faults = try self.readLiveFaults();
        _ = try self.readAndClearFaultFlags();
        if (live_faults.isCritical()) {
            try self.setChargeEnabled(false);
            return .fault_charge_suspended;
        }
        const st = try self.readStatus();
        if (st.watchdog_expired) {
            try self.kickWatchdog();
            try self.configure(cfg);
            return .watchdog_reloaded;
        }
        try self.kickWatchdog();
        return .healthy;
    }

    /// Evaluate JEITA/NTC pack temperature policy and apply clamped voltage,
    /// derated current, or cold/hot charge inhibition directly to the charger.
    pub fn applyJeitaPolicy(
        self: Bq25798,
        policy: *JeitaPolicy,
        pack_temp_milli_c: i32,
        base_cfg: Config,
    ) Error!JeitaDecision {
        const decision = policy.evaluate(pack_temp_milli_c, base_cfg.charge_voltage_mv, base_cfg.charge_current_ma);
        if (!decision.charge_allowed) {
            try self.setChargeEnabled(false);
            return decision;
        }
        _ = try self.setChargeVoltageMv(decision.effective_voltage_mv);
        _ = try self.setChargeCurrentMa(decision.effective_current_ma);
        if (base_cfg.enable_charge) try self.setChargeEnabled(true);
        return decision;
    }

    /// Monitor IINDPM/VINDPM regulation and VBUS sag, shedding battery charge
    /// current first, then input current on persistent brownout, and stepping
    /// back up cleanly after consecutive healthy ticks.
    pub fn serviceBrownoutRecovery(self: Bq25798, ctrl: *BrownoutController) Error!BrownoutAction {
        const st = try self.readStatus();
        const adc = try self.readAdc();

        if (!st.vbus_present) {
            ctrl.healthy_streak = 0;
            return .nominal;
        }

        if (st.vindpm_active and adc.vbus_mv > 0 and adc.vbus_mv < ctrl.vbus_collapse_mv) {
            ctrl.healthy_streak = 0;
            ctrl.charge_shed_suspended = true;
            try self.setChargeEnabled(false);
            return .suspended_charge_for_collapse;
        }

        if (st.vindpm_active or st.iindpm_active) {
            ctrl.healthy_streak = 0;
            if (ctrl.active_charge_ma > safety.min_charge_current_ma) {
                const next_chg = if (ctrl.active_charge_ma > ctrl.charge_step_ma + safety.min_charge_current_ma)
                    ctrl.active_charge_ma - ctrl.charge_step_ma
                else
                    safety.min_charge_current_ma;
                ctrl.active_charge_ma = try self.setChargeCurrentMa(next_chg);
                return .shed_charge_current;
            }
            if (ctrl.active_input_ma > safety.min_input_current_ma) {
                const next_inp = if (ctrl.active_input_ma > ctrl.input_step_ma + safety.min_input_current_ma)
                    ctrl.active_input_ma - ctrl.input_step_ma
                else
                    safety.min_input_current_ma;
                ctrl.active_input_ma = try self.setInputCurrentLimitMa(next_inp);
                return .shed_input_current;
            }
            return .shed_input_current;
        }

        if (ctrl.charge_shed_suspended or
            ctrl.active_charge_ma < ctrl.target_charge_ma or
            ctrl.active_input_ma < ctrl.target_input_ma)
        {
            ctrl.healthy_streak +|= 1;
            if (ctrl.healthy_streak < ctrl.recovery_healthy_ticks) return .nominal;
            ctrl.healthy_streak = 0;

            if (ctrl.charge_shed_suspended) {
                ctrl.charge_shed_suspended = false;
                ctrl.active_charge_ma = try self.setChargeCurrentMa(safety.min_charge_current_ma);
                try self.setChargeEnabled(true);
                return .recovered_step_up;
            }
            if (ctrl.active_input_ma < ctrl.target_input_ma) {
                const next_inp = @min(ctrl.target_input_ma, ctrl.active_input_ma +| ctrl.input_step_ma);
                ctrl.active_input_ma = try self.setInputCurrentLimitMa(next_inp);
                return .recovered_step_up;
            }
            const next_chg = @min(ctrl.target_charge_ma, ctrl.active_charge_ma +| ctrl.charge_step_ma);
            ctrl.active_charge_ma = try self.setChargeCurrentMa(next_chg);
            return .recovered_step_up;
        }

        return .nominal;
    }
};

test "bq25798 enforces 2S LiPo voltage, charge current, input current, and vsys clamps" {
    try std.testing.expectEqual(@as(u16, 6000), clampChargeVoltageMv(4200));
    try std.testing.expectEqual(@as(u16, 8400), clampChargeVoltageMv(12600));
    try std.testing.expectEqual(@as(u16, 8390), clampChargeVoltageMv(8399));
    try std.testing.expectEqual(@as(u16, 8200), clampChargeVoltageMv(8200));

    try std.testing.expectEqual(@as(u16, 50), clampChargeCurrentMa(10));
    try std.testing.expectEqual(@as(u16, 2000), clampChargeCurrentMa(5000));
    try std.testing.expectEqual(@as(u16, 1550), clampChargeCurrentMa(1559));

    try std.testing.expectEqual(@as(u16, 100), clampInputCurrentMa(0));
    try std.testing.expectEqual(@as(u16, 3300), clampInputCurrentMa(5000));

    try std.testing.expectEqual(@as(u16, 6000), clampVsysMinMv(3500));
    try std.testing.expectEqual(@as(u16, 8000), clampVsysMinMv(9500));
    try std.testing.expectEqual(@as(u16, 6750), clampVsysMinMv(6900));
}

test "bq25798 configure clamps unsafe 3S/4S requests to 2S limits and programs registers" {
    var m = mock.MockI2c{};
    const dev = m.addDevice(default_addr);
    dev.setReg8(reg.part_info, (@as(u8, part_number_bq25798) << 3) | 0x01);

    var ce = mock.MockGpio{ .level = .high };
    const drv = Bq25798.init(m.interface(), default_addr, ce.interface());

    try std.testing.expectEqual(@as(u3, 1), try drv.verifyPartId());
    try drv.configure(.{
        .charge_voltage_mv = 16800,
        .charge_current_ma = 4500,
        .input_current_ma = 5000,
        .vsys_min_mv = 12000,
        .input_voltage_mv = 24000,
        .enable_charge = true,
    });

    try std.testing.expectEqual(cell_count_2s_bits, dev.regs[reg.recharge_control] & cell_count_mask);
    try std.testing.expectEqual(@as(u16, 840), dev.getReg16Be(reg.charge_voltage_limit));
    try std.testing.expectEqual(@as(u16, 200), dev.getReg16Be(reg.charge_current_limit));
    try std.testing.expectEqual(@as(u16, 330), dev.getReg16Be(reg.input_current_limit));
    try std.testing.expectEqual(@as(u8, 22), dev.regs[reg.vsys_min]);
    try std.testing.expectEqual(bus.GpioLevel.low, ce.level);
    try std.testing.expect((dev.regs[reg.charger_control_0] & ctrl0_en_chg) != 0);
}

test "bq25798 rejects wrong part id" {
    var m = mock.MockI2c{};
    const dev = m.addDevice(default_addr);
    dev.setReg8(reg.part_info, 0x00);
    const drv = Bq25798.init(m.interface(), default_addr, null);
    try std.testing.expectError(Error.UnexpectedPartId, drv.verifyPartId());
}

test "bq25798 charge enable and hiz suspend control EN_CHG, EN_HIZ, and CE# pin" {
    var m = mock.MockI2c{};
    const dev = m.addDevice(default_addr);
    var ce = mock.MockGpio{ .level = .high };
    const drv = Bq25798.init(m.interface(), default_addr, ce.interface());

    try drv.setChargeEnabled(true);
    try std.testing.expectEqual(bus.GpioLevel.low, ce.level);
    try std.testing.expect((dev.regs[reg.charger_control_0] & ctrl0_en_chg) != 0);
    try std.testing.expect((dev.regs[reg.charger_control_0] & ctrl0_en_hiz) == 0);

    try drv.setHizSuspend(true);
    try std.testing.expectEqual(bus.GpioLevel.high, ce.level);
    try std.testing.expect((dev.regs[reg.charger_control_0] & ctrl0_en_chg) == 0);
    try std.testing.expect((dev.regs[reg.charger_control_0] & ctrl0_en_hiz) != 0);

    try drv.setHizSuspend(false);
    try std.testing.expect((dev.regs[reg.charger_control_0] & ctrl0_en_hiz) == 0);
}

test "bq25798 decodes VBUS, VSYS, VBAT, signed IBAT/IBUS, and TDIE ADC telemetry" {
    var m = mock.MockI2c{};
    const dev = m.addDevice(default_addr);
    dev.setReg16Be(reg.ibus_adc, 1850);
    dev.setReg16Be(reg.ibat_adc, @bitCast(@as(i16, -1240)));
    dev.setReg16Be(reg.vbus_adc, 15020);
    dev.setReg16Be(reg.vbat_adc, 7680);
    dev.setReg16Be(reg.vsys_adc, 7720);
    dev.setReg16Be(reg.tdie_adc, @bitCast(@as(i16, 83)));

    const drv = Bq25798.init(m.interface(), default_addr, null);
    const adc = try drv.readAdc();
    try std.testing.expectEqual(@as(i16, 1850), adc.ibus_ma);
    try std.testing.expectEqual(@as(i16, -1240), adc.ibat_ma);
    try std.testing.expectEqual(@as(u16, 15020), adc.vbus_mv);
    try std.testing.expectEqual(@as(u16, 7680), adc.vbat_mv);
    try std.testing.expectEqual(@as(u16, 7720), adc.vsys_mv);
    try std.testing.expectEqual(@as(i16, 415), adc.tdie_deci_c);
}

test "bq25798 suspends charge on critical fault and reloads limits on watchdog expiry" {
    var m = mock.MockI2c{};
    const dev = m.addDevice(default_addr);
    dev.clear_on_read[reg.fault_flag_0] = true;
    dev.clear_on_read[reg.fault_flag_1] = true;

    var ce = mock.MockGpio{ .level = .low };
    const drv = Bq25798.init(m.interface(), default_addr, ce.interface());
    const cfg: Config = .{
        .charge_voltage_mv = 8200,
        .charge_current_ma = 1500,
        .enable_charge = true,
    };

    dev.setReg8(reg.fault_status_0, 1 << 5);
    dev.setReg8(reg.fault_flag_0, 1 << 5);
    const act_fault = try drv.serviceWatchdogAndFaults(cfg);
    try std.testing.expectEqual(WatchdogAction.fault_charge_suspended, act_fault);
    try std.testing.expectEqual(bus.GpioLevel.high, ce.level);
    try std.testing.expectEqual(@as(u8, 0), dev.regs[reg.fault_flag_0]);

    dev.setReg8(reg.fault_status_0, 0);
    dev.setReg8(reg.charger_status_0, (1 << 5) | (1 << 3) | (1 << 0));
    const act_wd = try drv.serviceWatchdogAndFaults(cfg);
    try std.testing.expectEqual(WatchdogAction.watchdog_reloaded, act_wd);
    try std.testing.expectEqual(@as(u16, 820), dev.getReg16Be(reg.charge_voltage_limit));
    try std.testing.expectEqual(bus.GpioLevel.low, ce.level);
}

test "bq25798 JEITA/NTC policy derates cool/warm zones, inhibits cold/hot, and honors hysteresis" {
    var m = mock.MockI2c{};
    const dev = m.addDevice(default_addr);
    var ce = mock.MockGpio{ .level = .high };
    const drv = Bq25798.init(m.interface(), default_addr, ce.interface());
    const base_cfg: Config = .{ .charge_voltage_mv = 8400, .charge_current_ma = 2000, .enable_charge = true };
    var jeita = JeitaPolicy{};

    const d_norm = try drv.applyJeitaPolicy(&jeita, 25_000, base_cfg);
    try std.testing.expectEqual(JeitaZone.normal, d_norm.zone);
    try std.testing.expectEqual(@as(u16, 8400), d_norm.effective_voltage_mv);
    try std.testing.expectEqual(@as(u16, 2000), d_norm.effective_current_ma);
    try std.testing.expectEqual(bus.GpioLevel.low, ce.level);

    const d_warm = try drv.applyJeitaPolicy(&jeita, 42_000, base_cfg);
    try std.testing.expectEqual(JeitaZone.warm_derate, d_warm.zone);
    try std.testing.expectEqual(@as(u16, 8200), d_warm.effective_voltage_mv);
    try std.testing.expectEqual(@as(u16, 1000), d_warm.effective_current_ma);
    try std.testing.expectEqual(@as(u16, 820), dev.getReg16Be(reg.charge_voltage_limit));
    try std.testing.expectEqual(@as(u16, 100), dev.getReg16Be(reg.charge_current_limit));

    const d_hot = try drv.applyJeitaPolicy(&jeita, 46_000, base_cfg);
    try std.testing.expectEqual(JeitaZone.hot_inhibit, d_hot.zone);
    try std.testing.expect(!d_hot.charge_allowed);
    try std.testing.expectEqual(bus.GpioLevel.high, ce.level);

    const d_hyst = try drv.applyJeitaPolicy(&jeita, 44_000, base_cfg);
    try std.testing.expectEqual(JeitaZone.hot_inhibit, d_hyst.zone);
    try std.testing.expect(!d_hyst.charge_allowed);

    _ = try drv.applyJeitaPolicy(&jeita, 25_000, base_cfg);
    const d_cold = try drv.applyJeitaPolicy(&jeita, -1_000, base_cfg);
    try std.testing.expectEqual(JeitaZone.cold_inhibit, d_cold.zone);
    try std.testing.expectEqual(bus.GpioLevel.high, ce.level);

    const d_cool = try drv.applyJeitaPolicy(&jeita, 5_000, base_cfg);
    try std.testing.expectEqual(JeitaZone.cool_derate, d_cool.zone);
    try std.testing.expectEqual(@as(u16, 700), d_cool.effective_current_ma);
    try std.testing.expectEqual(bus.GpioLevel.low, ce.level);
}

test "bq25798 IINDPM/VINDPM brownout recovery sheds charge current, handles VBUS collapse, and recovers" {
    var m = mock.MockI2c{};
    const dev = m.addDevice(default_addr);
    var ce = mock.MockGpio{ .level = .low };
    const drv = Bq25798.init(m.interface(), default_addr, ce.interface());

    var ctrl = BrownoutController.init(550, 1000);
    ctrl.recovery_healthy_ticks = 2;
    dev.setReg16Be(reg.vbus_adc, 5000);

    dev.setReg8(reg.charger_status_0, (1 << 7) | (1 << 0));
    try std.testing.expectEqual(BrownoutAction.shed_charge_current, try drv.serviceBrownoutRecovery(&ctrl));
    try std.testing.expectEqual(@as(u16, 300), ctrl.active_charge_ma);
    try std.testing.expectEqual(BrownoutAction.shed_charge_current, try drv.serviceBrownoutRecovery(&ctrl));
    try std.testing.expectEqual(@as(u16, 50), ctrl.active_charge_ma);
    try std.testing.expectEqual(BrownoutAction.shed_input_current, try drv.serviceBrownoutRecovery(&ctrl));
    try std.testing.expectEqual(@as(u16, 800), ctrl.active_input_ma);

    dev.setReg8(reg.charger_status_0, (1 << 6) | (1 << 0));
    dev.setReg16Be(reg.vbus_adc, 4100);
    try std.testing.expectEqual(BrownoutAction.suspended_charge_for_collapse, try drv.serviceBrownoutRecovery(&ctrl));
    try std.testing.expectEqual(bus.GpioLevel.high, ce.level);

    dev.setReg8(reg.charger_status_0, (1 << 3) | (1 << 0));
    dev.setReg16Be(reg.vbus_adc, 5050);
    try std.testing.expectEqual(BrownoutAction.nominal, try drv.serviceBrownoutRecovery(&ctrl));
    try std.testing.expectEqual(BrownoutAction.recovered_step_up, try drv.serviceBrownoutRecovery(&ctrl));
    try std.testing.expectEqual(bus.GpioLevel.low, ce.level);
    try std.testing.expect(!ctrl.charge_shed_suspended);
}
