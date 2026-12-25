//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! TI TMP1075 I2C temperature sensor driver (7-bit address `0x49` in the
//! audio hot zone) with exact signed 12-bit Celsius decode, programmable
//! alert/hysteresis thresholds (`LLIM`/`HLIM`), and a tiered thermal policy
//! state machine (`.normal`, `.warm_throttle`, `.hot_disable_desktop_amp`,
//! `.critical_shutdown`).

const std = @import("std");
const bus = @import("bus.zig");
const mock = @import("mock.zig");

pub const default_addr: u7 = 0x49;
pub const expected_die_id_hi: u8 = 0x75;
pub const min_temp_milli_c: i32 = -55_000;
pub const max_temp_milli_c: i32 = 125_000;

/// TI TMP1075 register addresses (16-bit big-endian).
pub const reg = struct {
    pub const temp: u8 = 0x00;
    pub const cfgr: u8 = 0x01;
    pub const llim: u8 = 0x02;
    pub const hlim: u8 = 0x03;
    pub const die_id: u8 = 0x0F;
};

pub const Error = bus.BusError || bus.GpioError || error{
    UnexpectedDeviceId,
    OutOfRange,
    InvalidLimits,
    InvalidPolicy,
};

pub const ConversionRate = enum(u2) {
    ms27_5 = 0,
    ms55 = 1,
    ms110 = 2,
    ms220 = 3,
};

pub const FaultQueue = enum(u2) {
    f1 = 0,
    f2 = 1,
    f3 = 2,
    f4 = 3,
};

pub const AlertPolarity = enum(u1) {
    active_low = 0,
    active_high = 1,
};

pub const ThermostatMode = enum(u1) {
    comparator = 0,
    interrupt = 1,
};

pub const Config = struct {
    rate: ConversionRate = .ms55,
    fault_queue: FaultQueue = .f2,
    polarity: AlertPolarity = .active_low,
    thermostat_mode: ThermostatMode = .comparator,
    shutdown: bool = false,

    pub fn encode(self: Config) u16 {
        return (@as(u16, @backingInt(self.rate)) << 13) |
            (@as(u16, @backingInt(self.fault_queue)) << 11) |
            (@as(u16, @backingInt(self.polarity)) << 10) |
            (@as(u16, @backingInt(self.thermostat_mode)) << 9) |
            (@as(u16, @intFromBool(self.shutdown)) << 8);
    }
};

pub const AlertLimits = struct {
    low_milli_c: i32,
    high_milli_c: i32,
};

/// Tiered thermal safety policy matching the enclosure & audio amp budget.
pub const ThermalTier = enum(u8) {
    normal = 0,
    warm_throttle = 1,
    hot_disable_desktop_amp = 2,
    critical_shutdown = 3,
};

pub const PolicyThresholds = struct {
    warm_enter_mc: i32 = 45_000,
    warm_exit_mc: i32 = 42_000,
    hot_enter_mc: i32 = 50_000,
    hot_exit_mc: i32 = 47_000,
    critical_enter_mc: i32 = 60_000,
    critical_exit_mc: i32 = 55_000,
    /// When true, entering `.critical_shutdown` latches until explicitly cleared.
    latch_critical: bool = true,

    pub fn validate(self: PolicyThresholds) Error!void {
        if (self.warm_exit_mc >= self.warm_enter_mc) return Error.InvalidPolicy;
        if (self.hot_exit_mc >= self.hot_enter_mc) return Error.InvalidPolicy;
        if (self.critical_exit_mc >= self.critical_enter_mc) return Error.InvalidPolicy;
        if (self.warm_enter_mc >= self.hot_enter_mc) return Error.InvalidPolicy;
        if (self.hot_enter_mc >= self.critical_enter_mc) return Error.InvalidPolicy;
        if (self.warm_exit_mc >= self.hot_exit_mc) return Error.InvalidPolicy;
        if (self.hot_exit_mc >= self.critical_exit_mc) return Error.InvalidPolicy;
    }
};

pub const ThermalPolicy = struct {
    thresholds: PolicyThresholds,
    tier: ThermalTier = .normal,
    critical_latched: bool = false,

    pub fn init(thresholds: PolicyThresholds) Error!ThermalPolicy {
        try thresholds.validate();
        return .{ .thresholds = thresholds };
    }

    pub fn evaluate(self: *ThermalPolicy, temp_milli_c: i32) ThermalTier {
        const t = self.thresholds;

        if (temp_milli_c >= t.critical_enter_mc) {
            self.tier = .critical_shutdown;
            if (t.latch_critical) self.critical_latched = true;
            return self.tier;
        }
        if (self.critical_latched) {
            self.tier = .critical_shutdown;
            return self.tier;
        }

        switch (self.tier) {
            .normal => {
                if (temp_milli_c >= t.hot_enter_mc) {
                    self.tier = .hot_disable_desktop_amp;
                } else if (temp_milli_c >= t.warm_enter_mc) {
                    self.tier = .warm_throttle;
                }
            },
            .warm_throttle => {
                if (temp_milli_c >= t.hot_enter_mc) {
                    self.tier = .hot_disable_desktop_amp;
                } else if (temp_milli_c < t.warm_exit_mc) {
                    self.tier = .normal;
                }
            },
            .hot_disable_desktop_amp => {
                if (temp_milli_c < t.warm_exit_mc) {
                    self.tier = .normal;
                } else if (temp_milli_c < t.hot_exit_mc) {
                    self.tier = .warm_throttle;
                }
            },
            .critical_shutdown => {
                if (temp_milli_c < t.warm_exit_mc) {
                    self.tier = .normal;
                } else if (temp_milli_c < t.hot_exit_mc) {
                    self.tier = .warm_throttle;
                } else if (temp_milli_c < t.critical_exit_mc) {
                    self.tier = .hot_disable_desktop_amp;
                }
            },
        }
        return self.tier;
    }

    pub fn desktopAmpAllowed(self: ThermalPolicy) bool {
        return self.tier == .normal or self.tier == .warm_throttle;
    }

    pub fn isCriticalShutdown(self: ThermalPolicy) bool {
        return self.tier == .critical_shutdown;
    }

    pub fn clearCriticalLatch(self: *ThermalPolicy) void {
        self.critical_latched = false;
        if (self.tier == .critical_shutdown) self.tier = .hot_disable_desktop_amp;
    }
};

/// Lossless signed 12-bit decode to micro-degrees Celsius (`0.0625 degC/LSB` = `62_500 uC/LSB`).
pub fn decodeTempMicroC(raw: u16) i32 {
    const counts: i16 = @as(i16, @bitCast(raw)) >> 4;
    return @as(i32, counts) * 62_500;
}

/// Signed 12-bit decode to milli-degrees Celsius (truncated toward zero).
pub fn decodeTempMilliC(raw: u16) i32 {
    return @divTrunc(decodeTempMicroC(raw), 1000);
}

/// Encode milli-degrees Celsius into TMP1075 left-justified signed 12-bit format.
pub fn encodeTempRaw(temp_milli_c: i32) Error!u16 {
    if (temp_milli_c < min_temp_milli_c or temp_milli_c > max_temp_milli_c) {
        return Error.OutOfRange;
    }
    const counts: i16 = @intCast(@divTrunc(temp_milli_c * 16, 1000));
    const shifted: i16 = counts << 4;
    return @bitCast(shifted);
}

pub const Tmp1075 = struct {
    i2c: bus.I2cBus,
    addr: u7 = default_addr,
    alert_n: ?bus.GpioPin = null,
    polarity: AlertPolarity = .active_low,

    pub fn init(i2c: bus.I2cBus, addr: u7, alert_n: ?bus.GpioPin) Tmp1075 {
        return .{
            .i2c = i2c,
            .addr = addr,
            .alert_n = alert_n,
        };
    }

    pub fn verifyDeviceId(self: Tmp1075) Error!u16 {
        const id = try self.i2c.readReg16Be(self.addr, reg.die_id);
        if (@as(u8, @truncate(id >> 8)) != expected_die_id_hi) {
            return Error.UnexpectedDeviceId;
        }
        return id;
    }

    pub fn configure(self: *Tmp1075, cfg: Config) Error!void {
        self.polarity = cfg.polarity;
        try self.i2c.writeReg16Be(self.addr, reg.cfgr, cfg.encode());
    }

    pub fn setAlertLimits(self: Tmp1075, low_milli_c: i32, high_milli_c: i32) Error!void {
        if (low_milli_c >= high_milli_c) return Error.InvalidLimits;
        const low_raw = try encodeTempRaw(low_milli_c);
        const high_raw = try encodeTempRaw(high_milli_c);
        try self.i2c.writeReg16Be(self.addr, reg.llim, low_raw);
        try self.i2c.writeReg16Be(self.addr, reg.hlim, high_raw);
    }

    pub fn readAlertLimits(self: Tmp1075) Error!AlertLimits {
        const low_raw = try self.i2c.readReg16Be(self.addr, reg.llim);
        const high_raw = try self.i2c.readReg16Be(self.addr, reg.hlim);
        return .{
            .low_milli_c = decodeTempMilliC(low_raw),
            .high_milli_c = decodeTempMilliC(high_raw),
        };
    }

    pub fn readTempMicroC(self: Tmp1075) Error!i32 {
        const raw = try self.i2c.readReg16Be(self.addr, reg.temp);
        return decodeTempMicroC(raw);
    }

    pub fn readTempMilliC(self: Tmp1075) Error!i32 {
        const raw = try self.i2c.readReg16Be(self.addr, reg.temp);
        return decodeTempMilliC(raw);
    }

    /// Read optional hardware `ALERT` pin according to configured polarity.
    pub fn isAlertAsserted(self: Tmp1075) Error!bool {
        const pin = self.alert_n orelse return false;
        return switch (self.polarity) {
            .active_low => try pin.isLow(),
            .active_high => try pin.isHigh(),
        };
    }
};

test "tmp1075 decodes signed 12-bit positive, zero, fractional, and negative temperatures" {
    try std.testing.expectEqual(@as(i32, 125_000_000), decodeTempMicroC(0x7D00));
    try std.testing.expectEqual(@as(i32, 50_000), decodeTempMilliC(0x3200));
    try std.testing.expectEqual(@as(i32, 25_062_500), decodeTempMicroC(0x1910));
    try std.testing.expectEqual(@as(i32, 0), decodeTempMicroC(0x0000));
    try std.testing.expectEqual(@as(i32, -62_500), decodeTempMicroC(0xFFF0));
    try std.testing.expectEqual(@as(i32, -25_000), decodeTempMilliC(0xE700));
    try std.testing.expectEqual(@as(i32, -55_000), decodeTempMilliC(0xC900));

    const samples = [_]i32{ -55_000, -12_500, -250, 0, 250, 47_000, 50_000, 125_000 };
    for (samples) |mc| {
        const raw = try encodeTempRaw(mc);
        try std.testing.expectEqual(mc, decodeTempMilliC(raw));
    }
    try std.testing.expectError(Error.OutOfRange, encodeTempRaw(-56_000));
    try std.testing.expectError(Error.OutOfRange, encodeTempRaw(126_000));
}

test "tmp1075 programs alert/hysteresis limits, checks DIEID, and reads alert pin" {
    var m = mock.MockI2c{};
    const dev = m.addDevice(default_addr);
    dev.word16_mode = true;
    dev.word16_big_endian = true;
    dev.setReg16Be(reg.die_id, 0x7500);
    dev.setReg16Be(reg.temp, 0x3280);

    var alert = mock.MockGpio{ .level = .low };
    var drv = Tmp1075.init(m.interface(), default_addr, alert.interface());

    try std.testing.expectEqual(@as(u16, 0x7500), try drv.verifyDeviceId());
    try drv.configure(.{ .rate = .ms110, .fault_queue = .f4, .polarity = .active_low });
    try drv.setAlertLimits(47_000, 50_000);
    try std.testing.expectError(Error.InvalidLimits, drv.setAlertLimits(50_000, 50_000));
    try std.testing.expectError(Error.InvalidLimits, drv.setAlertLimits(55_000, 50_000));

    const lims = try drv.readAlertLimits();
    try std.testing.expectEqual(@as(i32, 47_000), lims.low_milli_c);
    try std.testing.expectEqual(@as(i32, 50_000), lims.high_milli_c);
    try std.testing.expectEqual(@as(i32, 50_500), try drv.readTempMilliC());
    try std.testing.expect(try drv.isAlertAsserted());

    alert.level = .high;
    try std.testing.expect(!(try drv.isAlertAsserted()));
}

test "tmp1075 tiered thermal policy enforces hysteresis without chatter and latches critical shutdown" {
    var policy = try ThermalPolicy.init(.{});

    try std.testing.expectEqual(ThermalTier.normal, policy.evaluate(44_999));
    try std.testing.expect(policy.desktopAmpAllowed());

    try std.testing.expectEqual(ThermalTier.warm_throttle, policy.evaluate(45_000));
    try std.testing.expect(policy.desktopAmpAllowed());
    try std.testing.expectEqual(ThermalTier.warm_throttle, policy.evaluate(42_000));
    try std.testing.expectEqual(ThermalTier.normal, policy.evaluate(41_999));

    try std.testing.expectEqual(ThermalTier.hot_disable_desktop_amp, policy.evaluate(50_000));
    try std.testing.expect(!policy.desktopAmpAllowed());
    try std.testing.expectEqual(ThermalTier.hot_disable_desktop_amp, policy.evaluate(47_000));
    try std.testing.expectEqual(ThermalTier.warm_throttle, policy.evaluate(46_500));
    try std.testing.expect(policy.desktopAmpAllowed());

    try std.testing.expectEqual(ThermalTier.critical_shutdown, policy.evaluate(60_000));
    try std.testing.expect(policy.isCriticalShutdown());
    try std.testing.expect(!policy.desktopAmpAllowed());
    try std.testing.expectEqual(ThermalTier.critical_shutdown, policy.evaluate(25_000));

    policy.clearCriticalLatch();
    try std.testing.expectEqual(ThermalTier.normal, policy.evaluate(25_000));
}

test "tmp1075 rejects inverted policy thresholds and supports unlatched critical mode" {
    try std.testing.expectError(Error.InvalidPolicy, ThermalPolicy.init(.{
        .warm_enter_mc = 50_000,
        .hot_enter_mc = 48_000,
    }));

    var policy = try ThermalPolicy.init(.{ .latch_critical = false });
    try std.testing.expectEqual(ThermalTier.critical_shutdown, policy.evaluate(62_000));
    try std.testing.expectEqual(ThermalTier.critical_shutdown, policy.evaluate(55_000));
    try std.testing.expectEqual(ThermalTier.hot_disable_desktop_amp, policy.evaluate(54_999));
    try std.testing.expectEqual(ThermalTier.normal, policy.evaluate(35_000));
}
