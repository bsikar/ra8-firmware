//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Analog Devices / Maxim MAX17261 ModelGauge m5 EZ 2S fuel gauge I2C driver
//! (7-bit address `0x36`, 16-bit little-endian registers). Provides SoC %,
//! remaining/full mAh, time-to-empty/full, cell/pack voltage, current,
//! temperature, 15%/8% low-battery nag hysteresis policy, POR recovery, and
//! CRC-32 protected learned-parameter save/restore across deep sleep.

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
    pub const qr_table_00: u8 = 0x12;
    pub const cycles: u8 = 0x17;
    pub const design_cap: u8 = 0x18;
    pub const avg_vcell: u8 = 0x19;
    pub const config: u8 = 0x1D;
    pub const ichg_term: u8 = 0x1E;
    pub const ttf: u8 = 0x20;
    pub const dev_name: u8 = 0x21;
    pub const qr_table_10: u8 = 0x22;
    pub const full_cap_nom: u8 = 0x23;
    pub const qr_table_20: u8 = 0x32;
    pub const rcomp0: u8 = 0x38;
    pub const temp_co: u8 = 0x39;
    pub const vempty: u8 = 0x3A;
    pub const fstat: u8 = 0x3D;
    pub const qr_table_30: u8 = 0x42;
    pub const dq_acc: u8 = 0x45;
    pub const dp_acc: u8 = 0x46;
    pub const model_cfg: u8 = 0xDB;
};

const status_por_bit: u16 = 1 << 1;
const config_aen_bit: u16 = 1 << 2;
const fstat_dnr_bit: u16 = 1 << 0;
const model_cfg_refresh_bit: u16 = 1 << 15;
const dp_acc_restore_value: u16 = 0x0C80;

pub const Error = bus.BusError || error{
    InvalidConfig,
    PorInitTimeout,
    CorruptLearnedParams,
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

/// CRC-32 protected ModelGauge m5 learned parameters persisted across deep
/// sleep or power loss (RCOMP0, TempCo, FullCapRep, FullCapNom, Cycles, QRTable00..30).
pub const LearnedParams = struct {
    pub const magic_value: u32 = 0x4D31_3732;
    pub const format_version: u16 = 1;
    pub const encoded_size: usize = 28;

    rcomp0: u16,
    temp_co: u16,
    full_cap_rep: u16,
    full_cap_nom: u16,
    cycles: u16,
    qr_table_00: u16,
    qr_table_10: u16,
    qr_table_20: u16,
    qr_table_30: u16,
    crc32: u32 = 0,

    pub fn computeCrc32(self: LearnedParams) u32 {
        var payload: [encoded_size - 4]u8 = undefined;
        self.writePayload(&payload);
        return std.hash.Crc32.hash(&payload);
    }

    pub fn withValidCrc(self: LearnedParams) LearnedParams {
        var copy = self;
        copy.crc32 = copy.computeCrc32();
        return copy;
    }

    pub fn validate(self: LearnedParams) Error!void {
        if (self.full_cap_rep == 0 or self.full_cap_nom == 0) return Error.CorruptLearnedParams;
        if (self.crc32 != self.computeCrc32()) return Error.CorruptLearnedParams;
    }

    fn writePayload(self: LearnedParams, out: *[encoded_size - 4]u8) void {
        std.mem.writeInt(u32, out[0..4], magic_value, .little);
        std.mem.writeInt(u16, out[4..6], format_version, .little);
        std.mem.writeInt(u16, out[6..8], self.rcomp0, .little);
        std.mem.writeInt(u16, out[8..10], self.temp_co, .little);
        std.mem.writeInt(u16, out[10..12], self.full_cap_rep, .little);
        std.mem.writeInt(u16, out[12..14], self.full_cap_nom, .little);
        std.mem.writeInt(u16, out[14..16], self.cycles, .little);
        std.mem.writeInt(u16, out[16..18], self.qr_table_00, .little);
        std.mem.writeInt(u16, out[18..20], self.qr_table_10, .little);
        std.mem.writeInt(u16, out[20..22], self.qr_table_20, .little);
        std.mem.writeInt(u16, out[22..24], self.qr_table_30, .little);
    }

    pub fn toBytes(self: LearnedParams) [encoded_size]u8 {
        var buf: [encoded_size]u8 = undefined;
        self.writePayload(buf[0 .. encoded_size - 4]);
        const crc = self.computeCrc32();
        std.mem.writeInt(u32, buf[encoded_size - 4 .. encoded_size], crc, .little);
        return buf;
    }

    pub fn fromBytes(raw: [encoded_size]u8) Error!LearnedParams {
        const magic = std.mem.readInt(u32, raw[0..4], .little);
        const ver = std.mem.readInt(u16, raw[4..6], .little);
        if (magic != magic_value or ver != format_version) return Error.CorruptLearnedParams;
        const stored_crc = std.mem.readInt(u32, raw[encoded_size - 4 .. encoded_size], .little);
        const calc_crc = std.hash.Crc32.hash(raw[0 .. encoded_size - 4]);
        if (stored_crc != calc_crc) return Error.CorruptLearnedParams;

        const params: LearnedParams = .{
            .rcomp0 = std.mem.readInt(u16, raw[6..8], .little),
            .temp_co = std.mem.readInt(u16, raw[8..10], .little),
            .full_cap_rep = std.mem.readInt(u16, raw[10..12], .little),
            .full_cap_nom = std.mem.readInt(u16, raw[12..14], .little),
            .cycles = std.mem.readInt(u16, raw[14..16], .little),
            .qr_table_00 = std.mem.readInt(u16, raw[16..18], .little),
            .qr_table_10 = std.mem.readInt(u16, raw[18..20], .little),
            .qr_table_20 = std.mem.readInt(u16, raw[20..22], .little),
            .qr_table_30 = std.mem.readInt(u16, raw[22..24], .little),
            .crc32 = stored_crc,
        };
        try params.validate();
        return params;
    }
};

pub const WakeRestoreOutcome = enum {
    already_retained,
    restored_learned,
    reinitialized_ez,
};

pub fn decodeSocPct(raw: u16) u8 {
    return @min(@as(u8, @truncate(raw >> 8)), 100);
}

pub fn decodeSocPermille(raw: u16) u16 {
    const val: u32 = (@as(u32, raw) * 10) / 256;
    return @intCast(@min(val, 1000));
}

pub fn decodeCapacityMah(raw: u16, r_sense_mohm: u16) u32 {
    if (r_sense_mohm == 0) return 0;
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
    if (r_sense_mohm == 0) return 0;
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

    /// Snapshot learned ModelGauge m5 parameters for retention RAM / NOR storage
    /// before entering deep sleep.
    pub fn saveLearnedParams(self: Max17261) Error!LearnedParams {
        const params: LearnedParams = .{
            .rcomp0 = try self.i2c.readReg16Le(self.addr, reg.rcomp0),
            .temp_co = try self.i2c.readReg16Le(self.addr, reg.temp_co),
            .full_cap_rep = try self.i2c.readReg16Le(self.addr, reg.full_cap_rep),
            .full_cap_nom = try self.i2c.readReg16Le(self.addr, reg.full_cap_nom),
            .cycles = try self.i2c.readReg16Le(self.addr, reg.cycles),
            .qr_table_00 = try self.i2c.readReg16Le(self.addr, reg.qr_table_00),
            .qr_table_10 = try self.i2c.readReg16Le(self.addr, reg.qr_table_10),
            .qr_table_20 = try self.i2c.readReg16Le(self.addr, reg.qr_table_20),
            .qr_table_30 = try self.i2c.readReg16Le(self.addr, reg.qr_table_30),
        };
        if (params.full_cap_rep == 0 or params.full_cap_nom == 0) return Error.CorruptLearnedParams;
        return params.withValidCrc();
    }

    /// Restore validated ModelGauge m5 learned parameters after deep sleep or POR.
    pub fn restoreLearnedParams(self: Max17261, params: LearnedParams, clock: bus.Clock) Error!void {
        try params.validate();
        try self.i2c.writeReg16Le(self.addr, reg.rcomp0, params.rcomp0);
        try self.i2c.writeReg16Le(self.addr, reg.temp_co, params.temp_co);
        try self.i2c.writeReg16Le(self.addr, reg.qr_table_00, params.qr_table_00);
        try self.i2c.writeReg16Le(self.addr, reg.qr_table_10, params.qr_table_10);
        try self.i2c.writeReg16Le(self.addr, reg.qr_table_20, params.qr_table_20);
        try self.i2c.writeReg16Le(self.addr, reg.qr_table_30, params.qr_table_30);
        try self.i2c.writeReg16Le(self.addr, reg.full_cap_nom, params.full_cap_nom);
        try self.i2c.writeReg16Le(self.addr, reg.full_cap_rep, params.full_cap_rep);
        try self.i2c.writeReg16Le(self.addr, reg.design_cap, params.full_cap_nom);
        try self.i2c.writeReg16Le(self.addr, reg.dq_acc, params.full_cap_nom / 16);
        try self.i2c.writeReg16Le(self.addr, reg.dp_acc, dp_acc_restore_value);
        try self.i2c.writeReg16Le(self.addr, reg.cycles, params.cycles);
        clock.delayMs(10);
        try self.clearPor();
    }

    /// Resume fuel gauge after deep sleep: fast no-op if POR is clear; restores
    /// validated learned parameters if available; otherwise runs full EZ init.
    pub fn wakeFromDeepSleep(
        self: Max17261,
        saved: ?LearnedParams,
        fallback_ez: EzConfig,
        clock: bus.Clock,
    ) Error!WakeRestoreOutcome {
        if (!(try self.isPorDetected())) return .already_retained;
        if (saved) |params| {
            if (params.validate()) {
                try self.restoreLearnedParams(params, clock);
                try self.setSocAlertThresholds(fallback_ez.soc_alert_min_pct, fallback_ez.soc_alert_max_pct);
                return .restored_learned;
            } else |_| {}
        }
        _ = try self.initializeEzModel(fallback_ez, clock);
        return .reinitialized_ez;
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

test "max17261 saves, serializes, validates CRC-32, and restores learned params across deep sleep" {
    var m = mock.MockI2c{};
    const dev = m.addDevice(default_addr);
    dev.word16_mode = true;

    dev.setReg16Le(reg.rcomp0, 0x004D);
    dev.setReg16Le(reg.temp_co, 0x223E);
    dev.setReg16Le(reg.full_cap_rep, 6912);
    dev.setReg16Le(reg.full_cap_nom, 6944);
    dev.setReg16Le(reg.cycles, 42);
    dev.setReg16Le(reg.qr_table_00, 0x1050);
    dev.setReg16Le(reg.qr_table_10, 0x2013);
    dev.setReg16Le(reg.qr_table_20, 0x0B04);
    dev.setReg16Le(reg.qr_table_30, 0x0885);

    const fg = try Max17261.init(m.interface(), default_addr, 10, 2);
    const saved = try fg.saveLearnedParams();
    var blob = saved.toBytes();
    const decoded = try LearnedParams.fromBytes(blob);
    try std.testing.expectEqual(saved.rcomp0, decoded.rcomp0);
    try std.testing.expectEqual(saved.qr_table_30, decoded.qr_table_30);

    blob[12] ^= 0x01;
    try std.testing.expectError(Error.CorruptLearnedParams, LearnedParams.fromBytes(blob));

    dev.regs16 = @splat(0);
    dev.setReg16Le(reg.status, status_por_bit);
    var clk = mock.MockClock{};
    const outcome = try fg.wakeFromDeepSleep(decoded, .{}, clk.interface());
    try std.testing.expectEqual(WakeRestoreOutcome.restored_learned, outcome);
    try std.testing.expect(!(try fg.isPorDetected()));
    try std.testing.expectEqual(@as(u16, 0x004D), dev.getReg16Le(reg.rcomp0));
    try std.testing.expectEqual(@as(u16, 0x223E), dev.getReg16Le(reg.temp_co));
    try std.testing.expectEqual(@as(u16, 6912), dev.getReg16Le(reg.full_cap_rep));
    try std.testing.expectEqual(@as(u16, 6944), dev.getReg16Le(reg.full_cap_nom));
    try std.testing.expectEqual(@as(u16, 6944 / 16), dev.getReg16Le(reg.dq_acc));
    try std.testing.expectEqual(dp_acc_restore_value, dev.getReg16Le(reg.dp_acc));
    try std.testing.expectEqual(@as(u16, 0x0885), dev.getReg16Le(reg.qr_table_30));

    try std.testing.expectEqual(WakeRestoreOutcome.already_retained, try fg.wakeFromDeepSleep(decoded, .{}, clk.interface()));

    dev.setReg16Le(reg.status, status_por_bit);
    dev.setReg16Le(reg.fstat, 0);
    dev.clear_on_read[reg.model_cfg] = true;
    var corrupt = decoded;
    corrupt.crc32 ^= 0xDEAD;
    try std.testing.expectEqual(WakeRestoreOutcome.reinitialized_ez, try fg.wakeFromDeepSleep(corrupt, .{}, clk.interface()));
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

test "max17261 decode helpers guard r_sense_mohm == 0 without division by zero" {
    try std.testing.expectEqual(@as(u32, 0), decodeCapacityMah(1000, 0));
    try std.testing.expectEqual(@as(i32, 0), decodeCurrentMa(0x1000, 0));
}
