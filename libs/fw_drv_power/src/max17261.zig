//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Analog Devices / Maxim MAX17261 ModelGauge m5 EZ 2S fuel gauge I2C driver
//! (7-bit address `0x36`, 16-bit little-endian registers). Provides SoC %,
//! remaining/full mAh, time-to-empty/full, cell/pack voltage, current,
//! temperature, 15%/8% low-battery nag hysteresis policy, and POR recovery.

const std = @import("std");
const bus = @import("bus.zig");
const mock = @import("mock.zig");

pub const default_addr: u7 = 0x36;
pub const default_r_sense_mohm: u16 = 10;
pub const default_cell_count: u8 = 2;
pub const default_design_cap_mah: u16 = 3500;

/// MAX17261 16-bit register map.
pub const reg = struct {
    pub const status: u8 = 0x00;
    pub const valrt_th: u8 = 0x01;
    pub const talrt_th: u8 = 0x02;
    pub const salrt_th: u8 = 0x03;
    pub const rep_cap: u8 = 0x05;
    pub const rep_soc: u8 = 0x06;
    pub const temp: u8 = 0x08;
    pub const vcell: u8 = 0x09;
    pub const current: u8 = 0x0A;
    pub const avg_current: u8 = 0x0B;
    pub const full_cap_rep: u8 = 0x10;
    pub const tte: u8 = 0x11;
    pub const design_cap: u8 = 0x18;
    pub const avg_vcell: u8 = 0x19;
    pub const config: u8 = 0x1D;
    pub const ichg_term: u8 = 0x1E;
    pub const ttf: u8 = 0x20;
    pub const dev_name: u8 = 0x21;
    pub const vempty: u8 = 0x3A;
    pub const fstat: u8 = 0x3D;
    pub const model_cfg: u8 = 0xDB;
};

const status_por_bit: u16 = 1 << 1;
const config_aen_bit: u16 = 1 << 2;
const fstat_dnr_bit: u16 = 1 << 0;
const model_cfg_refresh_bit: u16 = 1 << 15;

pub const Error = bus.BusError || error{
    InvalidConfig,
    PorInitTimeout,
};

pub const StatusFlags = struct {
    por: bool,
    soc_min_alert: bool,
    soc_max_alert: bool,
    volt_min_alert: bool,
    volt_max_alert: bool,
    temp_min_alert: bool,
    temp_max_alert: bool,
    curr_max_alert: bool,
    battery_removed: bool,

    pub fn decode(raw: u16) StatusFlags {
        return .{
            .por = (raw & status_por_bit) != 0,
            .soc_min_alert = (raw & (1 << 9)) != 0,
            .soc_max_alert = (raw & (1 << 8)) != 0,
            .volt_min_alert = (raw & (1 << 10)) != 0,
            .volt_max_alert = (raw & (1 << 12)) != 0,
            .temp_min_alert = (raw & (1 << 11)) != 0,
            .temp_max_alert = (raw & (1 << 13)) != 0,
            .curr_max_alert = (raw & (1 << 14)) != 0,
            .battery_removed = (raw & (1 << 15)) != 0,
        };
    }
};

/// Edge-triggered low-battery nag levels matching the 15% / 8% policy.
pub const NagLevel = enum(u8) {
    none = 0,
    low = 1,
    critical = 2,
};

pub const NagPolicy = struct {
    low_pct: u8 = 15,
    critical_pct: u8 = 8,
    rearm_hysteresis_pct: u8 = 3,
    low_raised: bool = false,
    critical_raised: bool = false,

    pub fn reset(self: *NagPolicy) void {
        self.low_raised = false;
        self.critical_raised = false;
    }

    pub fn currentBand(self: NagPolicy, soc_pct: u8) NagLevel {
        const soc = @min(soc_pct, 100);
        if (soc <= self.critical_pct) return .critical;
        if (soc <= self.low_pct) return .low;
        return .none;
    }

    /// Fold one SoC sample into the hysteresis monitor. Charging is silent and
    /// re-arms both bands; recovery past `threshold + rearm_hysteresis_pct`
    /// re-arms each band independently.
    pub fn step(self: *NagPolicy, soc_pct: u8, charging: bool) NagLevel {
        const soc = @min(soc_pct, 100);
        const low_rearm = @min(@as(u16, self.low_pct) + self.rearm_hysteresis_pct, 100);
        const crit_rearm = @min(@as(u16, self.critical_pct) + self.rearm_hysteresis_pct, 100);

        if (charging or soc > low_rearm) self.low_raised = false;
        if (charging or soc > crit_rearm) self.critical_raised = false;

        if (charging) return .none;

        var raised: NagLevel = .none;
        if (soc <= self.low_pct and !self.low_raised) {
            self.low_raised = true;
            raised = .low;
        }
        if (soc <= self.critical_pct and !self.critical_raised) {
            self.critical_raised = true;
            raised = .critical;
        }
        return raised;
    }
};

pub const EzConfig = struct {
    design_cap_mah: u16 = default_design_cap_mah,
    ichg_term_ma: u16 = 200,
    /// Per-cell empty voltage in mV (default 3.00 V/cell -> 6.00 V for 2S pack).
    vempty_cell_mv: u16 = 3000,
    /// Per-cell recovery voltage in mV (default 3.32 V/cell).
    vrecovery_cell_mv: u16 = 3320,
    soc_alert_min_pct: u8 = 15,
    soc_alert_max_pct: u8 = 100,
    poll_interval_ms: u32 = 10,
    max_poll_attempts: u16 = 80,
};

pub const Telemetry = struct {
    soc_pct: u8,
    soc_permille: u16,
    remaining_mah: u32,
    full_cap_mah: u32,
    cell_mv: u16,
    avg_cell_mv: u16,
    pack_mv: u16,
    current_ma: i32,
    avg_current_ma: i32,
    temp_milli_c: i32,
    tte_seconds: ?u32,
    ttf_seconds: ?u32,
    por_detected: bool,
};

pub fn decodeSocPct(raw: u16) u8 {
    return @min(@as(u8, @truncate(raw >> 8)), 100);
}

pub fn decodeSocPermille(raw: u16) u16 {
    const val: u32 = (@as(u32, raw) * 10) / 256;
    return @intCast(@min(val, 1000));
}

pub fn decodeCapacityMah(raw: u16, r_sense_mohm: u16) u32 {
    return (@as(u32, raw) * 5) / r_sense_mohm;
}

pub fn encodeCapacityRaw(mah: u16, r_sense_mohm: u16) u16 {
    const raw: u32 = (@as(u32, mah) * r_sense_mohm) / 5;
    return @intCast(@min(raw, std.math.maxInt(u16)));
}

pub fn decodeCellMv(raw: u16) u16 {
    return @intCast((@as(u32, raw) * 5) / 64);
}

pub fn decodeCurrentMa(raw: u16, r_sense_mohm: u16) i32 {
    const signed_raw: i16 = @bitCast(raw);
    const num: i64 = @as(i64, signed_raw) * 15625;
    const den: i64 = @as(i64, r_sense_mohm) * 10_000;
    return @intCast(@divTrunc(num, den));
}

pub fn encodeCurrentRaw(ma: u16, r_sense_mohm: u16) u16 {
    const num: u64 = @as(u64, ma) * r_sense_mohm * 10_000;
    return @intCast(@min(num / 15625, std.math.maxInt(u16)));
}

pub fn decodeTempMilliC(raw: u16) i32 {
    const signed_raw: i16 = @bitCast(raw);
    return @divTrunc(@as(i32, signed_raw) * 1000, 256);
}

pub fn decodeTimeSeconds(raw: u16) ?u32 {
    if (raw == 0xFFFF) return null;
    return (@as(u32, raw) * 45) / 8;
}

pub fn encodeVempty(vempty_cell_mv: u16, vrecovery_cell_mv: u16) u16 {
    const ve: u16 = @min(vempty_cell_mv / 10, 0x1FF);
    const vr: u16 = @min(vrecovery_cell_mv / 40, 0x7F);
    return (ve << 7) | vr;
}

pub const Max17261 = struct {
    i2c: bus.I2cBus,
    addr: u7 = default_addr,
    r_sense_mohm: u16 = default_r_sense_mohm,
    cell_count: u8 = default_cell_count,

    pub fn init(i2c: bus.I2cBus, addr: u7, r_sense_mohm: u16, cell_count: u8) Error!Max17261 {
        if (r_sense_mohm == 0 or cell_count == 0 or cell_count > 4) return Error.InvalidConfig;
        return .{
            .i2c = i2c,
            .addr = addr,
            .r_sense_mohm = r_sense_mohm,
            .cell_count = cell_count,
        };
    }

    pub fn readStatus(self: Max17261) Error!StatusFlags {
        const raw = try self.i2c.readReg16Le(self.addr, reg.status);
        return StatusFlags.decode(raw);
    }

    pub fn isPorDetected(self: Max17261) Error!bool {
        return (try self.readStatus()).por;
    }

    pub fn clearPor(self: Max17261) Error!void {
        _ = try self.i2c.updateReg16Le(self.addr, reg.status, status_por_bit, 0);
    }

    /// Program hardware SoC alert register `SALRT_TH` (`min_pct` low byte,
    /// `max_pct` high byte) and enable `CONFIG.Aen` for `ALRT#`.
    pub fn setSocAlertThresholds(self: Max17261, min_pct: u8, max_pct: u8) Error!void {
        if (min_pct > max_pct or max_pct > 100) return Error.InvalidConfig;
        const val: u16 = (@as(u16, max_pct) << 8) | min_pct;
        try self.i2c.writeReg16Le(self.addr, reg.salrt_th, val);
        _ = try self.i2c.updateReg16Le(self.addr, reg.config, 0, config_aen_bit);
    }

    /// Perform ModelGauge m5 EZ initialization when `STATUS.POR` is set.
    /// Returns `true` if EZ initialization executed, `false` if already valid.
    pub fn initializeEzModel(self: Max17261, cfg: EzConfig, clock: bus.Clock) Error!bool {
        if (!(try self.isPorDetected())) return false;

        var attempt: u16 = 0;
        while (attempt < cfg.max_poll_attempts) : (attempt += 1) {
            const fstat = try self.i2c.readReg16Le(self.addr, reg.fstat);
            if ((fstat & fstat_dnr_bit) == 0) break;
            clock.delayMs(cfg.poll_interval_ms);
        } else {
            return Error.PorInitTimeout;
        }

        try self.i2c.writeReg16Le(self.addr, reg.design_cap, encodeCapacityRaw(cfg.design_cap_mah, self.r_sense_mohm));
        try self.i2c.writeReg16Le(self.addr, reg.ichg_term, encodeCurrentRaw(cfg.ichg_term_ma, self.r_sense_mohm));
        try self.i2c.writeReg16Le(self.addr, reg.vempty, encodeVempty(cfg.vempty_cell_mv, cfg.vrecovery_cell_mv));
        try self.i2c.writeReg16Le(self.addr, reg.model_cfg, model_cfg_refresh_bit);

        attempt = 0;
        while (attempt < cfg.max_poll_attempts) : (attempt += 1) {
            const mcfg = try self.i2c.readReg16Le(self.addr, reg.model_cfg);
            if ((mcfg & model_cfg_refresh_bit) == 0) break;
            clock.delayMs(cfg.poll_interval_ms);
        } else {
            return Error.PorInitTimeout;
        }

        try self.setSocAlertThresholds(cfg.soc_alert_min_pct, cfg.soc_alert_max_pct);
        try self.clearPor();
        return true;
    }

    pub fn readTelemetry(self: Max17261) Error!Telemetry {
        const status = try self.readStatus();
        const soc_raw = try self.i2c.readReg16Le(self.addr, reg.rep_soc);
        const rep_cap_raw = try self.i2c.readReg16Le(self.addr, reg.rep_cap);
        const full_cap_raw = try self.i2c.readReg16Le(self.addr, reg.full_cap_rep);
        const vcell_raw = try self.i2c.readReg16Le(self.addr, reg.vcell);
        const avg_vcell_raw = try self.i2c.readReg16Le(self.addr, reg.avg_vcell);
        const curr_raw = try self.i2c.readReg16Le(self.addr, reg.current);
        const avg_curr_raw = try self.i2c.readReg16Le(self.addr, reg.avg_current);
        const temp_raw = try self.i2c.readReg16Le(self.addr, reg.temp);
        const tte_raw = try self.i2c.readReg16Le(self.addr, reg.tte);
        const ttf_raw = try self.i2c.readReg16Le(self.addr, reg.ttf);

        const cell_mv = decodeCellMv(vcell_raw);
        return .{
            .soc_pct = decodeSocPct(soc_raw),
            .soc_permille = decodeSocPermille(soc_raw),
            .remaining_mah = decodeCapacityMah(rep_cap_raw, self.r_sense_mohm),
            .full_cap_mah = decodeCapacityMah(full_cap_raw, self.r_sense_mohm),
            .cell_mv = cell_mv,
            .avg_cell_mv = decodeCellMv(avg_vcell_raw),
            .pack_mv = cell_mv *| self.cell_count,
            .current_ma = decodeCurrentMa(curr_raw, self.r_sense_mohm),
            .avg_current_ma = decodeCurrentMa(avg_curr_raw, self.r_sense_mohm),
            .temp_milli_c = decodeTempMilliC(temp_raw),
            .tte_seconds = decodeTimeSeconds(tte_raw),
            .ttf_seconds = decodeTimeSeconds(ttf_raw),
            .por_detected = status.por,
        };
    }
};

test "max17261 decodes 2S telemetry accurately including signed current and temp" {
    var m = mock.MockI2c{};
    const dev = m.addDevice(default_addr);
    dev.word16_mode = true;

    dev.setReg16Le(reg.status, 0x0000);
    dev.setReg16Le(reg.rep_soc, (72 << 8) | 128);
    dev.setReg16Le(reg.rep_cap, 5075);
    dev.setReg16Le(reg.full_cap_rep, 7000);
    dev.setReg16Le(reg.vcell, 47360);
    dev.setReg16Le(reg.avg_vcell, 47360);
    dev.setReg16Le(reg.current, @bitCast(@as(i16, -6400)));
    dev.setReg16Le(reg.avg_current, @bitCast(@as(i16, -3200)));
    dev.setReg16Le(reg.temp, @bitCast(@as(i16, -10 * 256)));
    dev.setReg16Le(reg.tte, 640);
    dev.setReg16Le(reg.ttf, 0xFFFF);

    const fg = try Max17261.init(m.interface(), default_addr, 10, 2);
    const t = try fg.readTelemetry();
    try std.testing.expectEqual(@as(u8, 72), t.soc_pct);
    try std.testing.expectEqual(@as(u16, 725), t.soc_permille);
    try std.testing.expectEqual(@as(u32, 2537), t.remaining_mah);
    try std.testing.expectEqual(@as(u32, 3500), t.full_cap_mah);
    try std.testing.expectEqual(@as(u16, 3700), t.cell_mv);
    try std.testing.expectEqual(@as(u16, 7400), t.pack_mv);
    try std.testing.expectEqual(@as(i32, -1000), t.current_ma);
    try std.testing.expectEqual(@as(i32, -500), t.avg_current_ma);
    try std.testing.expectEqual(@as(i32, -10_000), t.temp_milli_c);
    try std.testing.expectEqual(@as(?u32, 3600), t.tte_seconds);
    try std.testing.expectEqual(@as(?u32, null), t.ttf_seconds);
    try std.testing.expect(!t.por_detected);
}

test "max17261 enforces 15% low and 8% critical nag policy with hysteresis" {
    var policy = NagPolicy{};
    try std.testing.expectEqual(NagLevel.none, policy.step(16, false));
    try std.testing.expectEqual(NagLevel.low, policy.step(15, false));
    try std.testing.expectEqual(NagLevel.none, policy.step(14, false));
    try std.testing.expectEqual(NagLevel.none, policy.step(18, false));
    try std.testing.expectEqual(NagLevel.none, policy.step(15, false));

    try std.testing.expectEqual(NagLevel.critical, policy.step(8, false));
    try std.testing.expectEqual(NagLevel.none, policy.step(5, false));
    try std.testing.expectEqual(NagLevel.none, policy.step(11, false));
    try std.testing.expectEqual(NagLevel.none, policy.step(8, false));

    try std.testing.expectEqual(NagLevel.none, policy.step(12, false));
    try std.testing.expectEqual(NagLevel.critical, policy.step(8, false));

    try std.testing.expectEqual(NagLevel.none, policy.step(8, true));
    try std.testing.expectEqual(NagLevel.low, policy.step(15, false));
    try std.testing.expectEqual(NagLevel.critical, policy.step(7, false));
}

test "max17261 detects POR, executes EZ init, programs 15% SALRT_TH, and clears POR" {
    var m = mock.MockI2c{};
    const dev = m.addDevice(default_addr);
    dev.word16_mode = true;
    dev.setReg16Le(reg.status, status_por_bit);
    dev.setReg16Le(reg.fstat, 0x0000);
    dev.setReg16Le(reg.model_cfg, 0x0000);
    dev.clear_on_read[reg.model_cfg] = true;

    var clk = mock.MockClock{};
    const fg = try Max17261.init(m.interface(), default_addr, 10, 2);
    try std.testing.expect(try fg.isPorDetected());

    const ran = try fg.initializeEzModel(.{
        .design_cap_mah = 3500,
        .soc_alert_min_pct = 15,
        .soc_alert_max_pct = 100,
    }, clk.interface());
    try std.testing.expect(ran);
    try std.testing.expect(!(try fg.isPorDetected()));
    try std.testing.expectEqual(@as(u16, 7000), dev.getReg16Le(reg.design_cap));
    try std.testing.expectEqual(@as(u16, (100 << 8) | 15), dev.getReg16Le(reg.salrt_th));
    try std.testing.expect((dev.getReg16Le(reg.config) & config_aen_bit) != 0);
    try std.testing.expect(!(try fg.initializeEzModel(.{}, clk.interface())));
}

test "max17261 reports PorInitTimeout when DNR never clears" {
    var m = mock.MockI2c{};
    const dev = m.addDevice(default_addr);
    dev.word16_mode = true;
    dev.setReg16Le(reg.status, status_por_bit);
    dev.setReg16Le(reg.fstat, fstat_dnr_bit);

    var clk = mock.MockClock{};
    const fg = try Max17261.init(m.interface(), default_addr, 10, 2);
    try std.testing.expectError(Error.PorInitTimeout, fg.initializeEzModel(.{
        .poll_interval_ms = 5,
        .max_poll_attempts = 4,
    }, clk.interface()));
    try std.testing.expectEqual(@as(u64, 20), clk.total_delayed_ms);
}

test "max17261 validates invalid init and alert parameters" {
    var m = mock.MockI2c{};
    _ = m.addDevice(default_addr);
    try std.testing.expectError(Error.InvalidConfig, Max17261.init(m.interface(), default_addr, 0, 2));
    try std.testing.expectError(Error.InvalidConfig, Max17261.init(m.interface(), default_addr, 10, 0));

    const fg = try Max17261.init(m.interface(), default_addr, 10, 2);
    try std.testing.expectError(Error.InvalidConfig, fg.setSocAlertThresholds(50, 40));
    try std.testing.expectError(Error.InvalidConfig, fg.setSocAlertThresholds(15, 101));
}
