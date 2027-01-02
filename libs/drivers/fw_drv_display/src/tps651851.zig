//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! TI TPS651851 E-Ink HV PMIC Zig driver (`0x68` primary, `0x48` alt).
//!
//! Enforces strict E-Ink Carta rail sequencing:
//! - Power-up:   `V3P3` -> `VNEG` (-15V) -> `VEE` (-20V) -> `VPOS` (+15V) -> `VDDH` (+22V) -> `VCOM`
//! - Power-down: `VCOM` -> `VDDH` -> `VPOS` -> `VEE` -> `VNEG` -> `V3P3`
//! - Programmable 9-bit `VCOM` DAC (`0..-5.11 V`, `10 mV/LSB`) with barcode
//!   calibration window enforcement, die temperature readout, and PG/fault
//!   abort with automatic emergency discharge.

const std = @import("std");
const bus = @import("bus.zig");
const mock_bus = @import("mock_bus.zig");

/// Primary 7-bit I2C address on `I2C_PWR` (`IIC2_A`, behind `PCA9306DCUR`).
pub const default_addr: u7 = 0x68;
/// Factory alternate 7-bit I2C address.
pub const alt_factory_addr: u7 = 0x48;

/// TPS651851 9-bit VCOM DAC step size in millivolts (negative rail).
pub const vcom_step_mv: u16 = 10;
/// Maximum representable 9-bit VCOM magnitude (`511 * 10 mV = -5.11 V`).
pub const vcom_hw_max_mv: u16 = 5110;
/// Conservative default barcode calibration bounds for E Ink Carta 1300 panels.
pub const default_vcom_min_mv: u16 = 500;
pub const default_vcom_max_mv: u16 = 3500;

/// TPS651851 register map (`SLVSAQ8G`).
pub const Reg = enum(u8) {
    tmst_value = 0x00,
    enable = 0x01,
    vadj = 0x02,
    vcom1 = 0x03,
    vcom2 = 0x04,
    int_en1 = 0x05,
    int_en2 = 0x06,
    int1 = 0x07,
    int2 = 0x08,
    upseq0 = 0x09,
    upseq1 = 0x0A,
    dwnseq0 = 0x0B,
    dwnseq1 = 0x0C,
    tmst1 = 0x0D,
    tmst2 = 0x0E,
    pg = 0x0F,
    revid = 0x10,
};

/// `ENABLE` (0x01) register bitmasks.
pub const enable_bits = struct {
    pub const active: u8 = 1 << 7;
    pub const standby: u8 = 1 << 6;
    pub const v3p3_en: u8 = 1 << 5;
    pub const vcom_en: u8 = 1 << 4;
    pub const vddh_en: u8 = 1 << 3;
    pub const vpos_en: u8 = 1 << 2;
    pub const vee_en: u8 = 1 << 1;
    pub const vneg_en: u8 = 1 << 0;
    pub const all_hv: u8 = active | v3p3_en | vcom_en | vddh_en | vpos_en | vee_en | vneg_en;
};

/// `TMST1` (0x0D) register bitmasks.
pub const tmst1_bits = struct {
    pub const read_therm: u8 = 1 << 7;
    pub const conv_end: u8 = 1 << 5;
};

/// `VADJ` (0x02) ±VPOS/VNEG rail trim setting.
pub const VadjLevel = enum(u3) {
    v15_00 = 0b011,
    v14_75 = 0b100,
    v14_50 = 0b101,
    v14_25 = 0b110,
};

/// Hardware power-up / power-down strobe slot (`UPSEQ0` / `DWNSEQ0`).
pub const Strobe = enum(u2) {
    strobe1 = 0b00,
    strobe2 = 0b01,
    strobe3 = 0b10,
    strobe4 = 0b11,
};

/// Delay between consecutive sequencing strobes (`UPSEQ1` / `DWNSEQ1`).
pub const StrobeDelay = enum(u2) {
    ms3 = 0b00,
    ms6 = 0b01,
    ms9 = 0b10,
    ms12 = 0b11,
};

/// Strobe assignment for the four HV rails (`UPSEQ0` / `DWNSEQ0`).
pub const RailSequence = struct {
    vneg: Strobe,
    vee: Strobe,
    vpos: Strobe,
    vddh: Strobe,

    /// Strict Carta power-up order: `VNEG -> VEE -> VPOS -> VDDH` (`0xE4`).
    pub const strict_power_up: RailSequence = .{
        .vneg = .strobe1,
        .vee = .strobe2,
        .vpos = .strobe3,
        .vddh = .strobe4,
    };

    /// Strict reverse power-down order: `VDDH -> VPOS -> VEE -> VNEG` (`0x1B`).
    pub const strict_power_down: RailSequence = .{
        .vddh = .strobe1,
        .vpos = .strobe2,
        .vee = .strobe3,
        .vneg = .strobe4,
    };

    /// Encode into the TPS651851 `UPSEQ0`/`DWNSEQ0` register byte format:
    /// `[7:6]=VDDH`, `[5:4]=VPOS`, `[3:2]=VEE`, `[1:0]=VNEG`.
    pub fn encode(self: RailSequence) u8 {
        return (@as(u8, @backingInt(self.vddh)) << 6) |
            (@as(u8, @backingInt(self.vpos)) << 4) |
            (@as(u8, @backingInt(self.vee)) << 2) |
            @as(u8, @backingInt(self.vneg));
    }

    /// Require strictly ordered `VNEG < VEE < VPOS < VDDH` power-up sequencing.
    pub fn isStrictPowerUp(self: RailSequence) bool {
        return @backingInt(self.vneg) < @backingInt(self.vee) and
            @backingInt(self.vee) < @backingInt(self.vpos) and
            @backingInt(self.vpos) < @backingInt(self.vddh);
    }

    /// Require strictly ordered `VDDH < VPOS < VEE < VNEG` power-down sequencing.
    pub fn isStrictPowerDown(self: RailSequence) bool {
        return @backingInt(self.vddh) < @backingInt(self.vpos) and
            @backingInt(self.vpos) < @backingInt(self.vee) and
            @backingInt(self.vee) < @backingInt(self.vneg);
    }
};

/// Strobe inter-rail delay configuration (`UPSEQ1` / `DWNSEQ1`).
pub const SeqDelays = struct {
    dly1: StrobeDelay = .ms3,
    dly2: StrobeDelay = .ms3,
    dly3: StrobeDelay = .ms3,
    dly4: StrobeDelay = .ms3,

    pub fn encode(self: SeqDelays) u8 {
        return (@as(u8, @backingInt(self.dly4)) << 6) |
            (@as(u8, @backingInt(self.dly3)) << 4) |
            (@as(u8, @backingInt(self.dly2)) << 2) |
            @as(u8, @backingInt(self.dly1));
    }
};

/// Barcode-calibrated VCOM safety window (positive magnitude in mV).
pub const VcomLimits = struct {
    min_mv: u16 = default_vcom_min_mv,
    max_mv: u16 = default_vcom_max_mv,

    pub fn isValid(self: VcomLimits) bool {
        return self.min_mv > 0 and self.min_mv <= self.max_mv and self.max_mv <= vcom_hw_max_mv;
    }

    pub fn contains(self: VcomLimits, mv: u16) bool {
        return self.isValid() and mv >= self.min_mv and mv <= self.max_mv;
    }

    pub fn clamp(self: VcomLimits, mv: u16) u16 {
        if (mv < self.min_mv) return self.min_mv;
        if (mv > self.max_mv) return self.max_mv;
        return mv;
    }
};

/// Encoded 9-bit TPS651851 VCOM register pair (`VCOM1` + `VCOM2[0]`).
pub const VcomCode = struct {
    vcom1: u8,
    vcom2_bit0: u1,
    quantized_mv: u16,
};

/// Quantize a positive VCOM magnitude (in mV, representing `-mv`) to the 9-bit DAC.
pub fn encodeVcom(magnitude_mv: u16) Error!VcomCode {
    if (magnitude_mv > vcom_hw_max_mv) return error.VcomOutOfRange;
    const rounded_steps: u16 = @intCast(@min(@as(u32, 511), (@as(u32, magnitude_mv) + (vcom_step_mv / 2)) / vcom_step_mv));
    return .{
        .vcom1 = @truncate(rounded_steps & 0xFF),
        .vcom2_bit0 = @truncate((rounded_steps >> 8) & 1),
        .quantized_mv = rounded_steps * vcom_step_mv,
    };
}

/// Decoded `PG` (0x0F) Power-Good register status.
pub const PgStatus = struct {
    raw: u8 = 0,

    pub const hv_mask: u8 = 0xFA; // VB(7), VDDH(6), VN(5), VPOS(4), VEE(3), VNEG(1)

    pub fn vbGood(self: PgStatus) bool {
        return (self.raw & (1 << 7)) != 0;
    }
    pub fn vddhGood(self: PgStatus) bool {
        return (self.raw & (1 << 6)) != 0;
    }
    pub fn vnGood(self: PgStatus) bool {
        return (self.raw & (1 << 5)) != 0;
    }
    pub fn vposGood(self: PgStatus) bool {
        return (self.raw & (1 << 4)) != 0;
    }
    pub fn veeGood(self: PgStatus) bool {
        return (self.raw & (1 << 3)) != 0;
    }
    pub fn vnegGood(self: PgStatus) bool {
        return (self.raw & (1 << 1)) != 0;
    }
    pub fn allHvGood(self: PgStatus) bool {
        return (self.raw & hv_mask) == hv_mask;
    }
    pub fn anyHvActive(self: PgStatus) bool {
        return (self.raw & hv_mask) != 0;
    }
};

/// Decoded fault snapshot from `PG`, `INT1`, and `INT2`.
pub const FaultStatus = struct {
    pg: PgStatus = .{},
    int1: u8 = 0,
    int2: u8 = 0,

    pub const int1_tsd: u8 = 1 << 6;
    pub const int1_hot: u8 = 1 << 5;
    pub const int1_uvlo: u8 = 1 << 2;

    pub const int2_vb_uv: u8 = 1 << 7;
    pub const int2_vddh_uv: u8 = 1 << 6;
    pub const int2_vn_uv: u8 = 1 << 5;
    pub const int2_vpos_uv: u8 = 1 << 4;
    pub const int2_vee_uv: u8 = 1 << 3;
    pub const int2_vcomf: u8 = 1 << 2;
    pub const int2_vneg_uv: u8 = 1 << 1;
    pub const int2_uv_mask: u8 = int2_vb_uv | int2_vddh_uv | int2_vn_uv | int2_vpos_uv | int2_vee_uv | int2_vneg_uv;

    pub fn hasThermalShutdown(self: FaultStatus) bool {
        return (self.int1 & int1_tsd) != 0;
    }

    pub fn hasVcomFault(self: FaultStatus) bool {
        return (self.int2 & int2_vcomf) != 0;
    }

    pub fn hasUndervoltage(self: FaultStatus) bool {
        return (self.int1 & int1_uvlo) != 0 or (self.int2 & int2_uv_mask) != 0;
    }

    pub fn hasFatalFault(self: FaultStatus) bool {
        return self.hasThermalShutdown() or self.hasVcomFault() or self.hasUndervoltage();
    }
};

/// Driver power state.
pub const PowerState = enum {
    uninitialized,
    sleep,
    standby,
    active,
    faulted,
};

/// TPS651851 driver configuration.
pub const Config = struct {
    addr: u7 = default_addr,
    vadj: VadjLevel = .v15_00,
    up_seq: RailSequence = RailSequence.strict_power_up,
    down_seq: RailSequence = RailSequence.strict_power_down,
    up_delays: SeqDelays = .{},
    down_delays: SeqDelays = .{ .dly1 = .ms6, .dly2 = .ms6, .dly3 = .ms6, .dly4 = .ms6 },
    vcom_limits: VcomLimits = .{},
    wakeup_settle_ms: u32 = 2,
    v3p3_settle_ms: u32 = 2,
    pg_poll_interval_ms: u32 = 2,
    pg_timeout_ms: u32 = 100,
    discharge_timeout_ms: u32 = 100,
    temp_timeout_ms: u32 = 50,
};

/// Errors produced by `tps651851.Driver`.
pub const Error = error{
    InvalidConfig,
    InvalidSequence,
    InvalidDeviceId,
    NotInitialized,
    VcomNotCalibrated,
    VcomOutOfRange,
    PowerGoodTimeout,
    ThermalShutdown,
    UndervoltageFault,
    VcomFault,
    TempConversionTimeout,
} || bus.I2cError || bus.GpioError;

/// TI TPS651851 E-Ink HV PMIC controller.
pub const Driver = struct {
    i2c: bus.I2cBus,
    wakeup: bus.GpioPin,
    pwrup: bus.GpioPin,
    vcom_ctrl: bus.GpioPin,
    pwrgood: bus.GpioPin,
    int_n: ?bus.GpioPin = null,
    clock: bus.Clock,
    config: Config = .{},

    state: PowerState = .uninitialized,
    rev_id: u8 = 0,
    calibrated_vcom_mv: ?u16 = null,
    last_fault: FaultStatus = .{},

    /// Validate configuration, probe `REVID`, program strict up/down sequences,
    /// and leave HV rails safely disabled in sleep mode.
    pub fn init(self: *Driver) Error!void {
        if (!self.config.vcom_limits.isValid()) return error.InvalidConfig;
        if (!self.config.up_seq.isStrictPowerUp()) return error.InvalidSequence;
        if (!self.config.down_seq.isStrictPowerDown()) return error.InvalidSequence;
        if (self.config.pg_poll_interval_ms == 0) return error.InvalidConfig;

        // Guarantee safe starting state before waking I2C interface.
        try self.vcom_ctrl.setLow();
        try self.pwrup.setLow();
        try self.wakeup.setHigh();
        self.clock.delayMs(self.config.wakeup_settle_ms);

        errdefer self.emergencyShutdown();

        const rev = try self.readReg(.revid);
        if (rev == 0x00 or rev == 0xFF) return error.InvalidDeviceId;
        self.rev_id = rev;

        // Ensure standby before programming sequencing registers.
        try self.writeReg(.enable, enable_bits.standby);
        try self.writeReg(.vadj, @backingInt(self.config.vadj));
        try self.writeReg(.upseq0, self.config.up_seq.encode());
        try self.writeReg(.upseq1, self.config.up_delays.encode());
        try self.writeReg(.dwnseq0, self.config.down_seq.encode());
        try self.writeReg(.dwnseq1, self.config.down_delays.encode());

        // Enable thermal, UVLO, rail UV, and VCOM fault reporting.
        try self.writeReg(.int_en1, FaultStatus.int1_tsd | FaultStatus.int1_hot | FaultStatus.int1_uvlo);
        try self.writeReg(.int_en2, FaultStatus.int2_uv_mask | FaultStatus.int2_vcomf);

        // Clear any stale power-on status flags.
        _ = try self.readReg(.int1);
        _ = try self.readReg(.int2);

        // Enter low-power sleep until explicitly powered up.
        try self.wakeup.setLow();
        self.state = .sleep;
    }

    /// Program calibrated panel VCOM magnitude (in mV, representing `-mv`).
    /// Rejects any value outside `config.vcom_limits`.
    pub fn setVcomMv(self: *Driver, magnitude_mv: u16) Error!u16 {
        if (self.state == .uninitialized) return error.NotInitialized;
        if (!self.config.vcom_limits.contains(magnitude_mv)) return error.VcomOutOfRange;

        const code = try encodeVcom(magnitude_mv);
        const was_asleep = (self.state == .sleep);
        if (was_asleep) try self.wakeToStandby();
        errdefer if (was_asleep) self.emergencyShutdown();

        try self.writeReg(.vcom1, code.vcom1);
        const existing_vcom2 = try self.readReg(.vcom2);
        const next_vcom2: u8 = (existing_vcom2 & 0xFE) | @as(u8, code.vcom2_bit0);
        try self.writeReg(.vcom2, next_vcom2);
        self.calibrated_vcom_mv = code.quantized_mv;

        if (was_asleep) {
            try self.wakeup.setLow();
            self.state = .sleep;
        }
        return code.quantized_mv;
    }

    /// Clamp a candidate barcode VCOM magnitude to `config.vcom_limits` and program it.
    pub fn setVcomClampedMv(self: *Driver, magnitude_mv: u16) Error!u16 {
        if (!self.config.vcom_limits.isValid()) return error.InvalidConfig;
        return self.setVcomMv(self.config.vcom_limits.clamp(magnitude_mv));
    }

    /// Execute strict power-up sequence (`V3P3` -> `VNEG/VEE/VPOS/VDDH` -> PG verify -> `VCOM`).
    /// Automatically aborts and discharges HV rails on any fault or timeout.
    pub fn powerUp(self: *Driver) Error!void {
        if (self.state == .uninitialized) return error.NotInitialized;
        if (self.state == .active) return;
        if (self.calibrated_vcom_mv == null) return error.VcomNotCalibrated;

        errdefer self.emergencyShutdown();

        if (self.state == .sleep or self.state == .faulted) {
            try self.wakeToStandby();
        }

        // Re-verify programmed sequence registers match strict safety invariants.
        try self.writeReg(.upseq0, self.config.up_seq.encode());
        try self.writeReg(.dwnseq0, self.config.down_seq.encode());

        // Step 1: Enable 3.3V logic rail (`EPD_VDD`) first before any HV rail.
        try self.writeReg(.enable, enable_bits.standby | enable_bits.v3p3_en);
        self.clock.delayMs(self.config.v3p3_settle_ms);

        // Clear fault latches before HV ramp.
        _ = try self.readReg(.int1);
        _ = try self.readReg(.int2);

        // Step 2: Assert `PWRUP` and command `ACTIVE` with all HV rails enabled.
        try self.pwrup.setHigh();
        try self.writeReg(.enable, enable_bits.all_hv);

        // Step 3: Poll `EPD_PWRGOOD` GPIO + `PG` register + fault registers with bounded timeout.
        const start_ms = self.clock.nowMs();
        while (true) {
            const faults = try self.checkFaults();
            if (faults.hasFatalFault()) {
                return classifyFault(faults);
            }
            const pg_pin_high = try self.pwrgood.readBool();
            if (pg_pin_high and faults.pg.allHvGood()) {
                break;
            }
            if (self.clock.nowMs() - start_ms >= self.config.pg_timeout_ms) {
                return error.PowerGoodTimeout;
            }
            self.clock.delayMs(self.config.pg_poll_interval_ms);
        }

        // Step 4: Enable `VCOM_CTRL` only after all HV rails confirm Power-Good.
        try self.vcom_ctrl.setHigh();
        self.state = .active;
    }

    /// Execute strict reverse power-down sequence (`VCOM` -> `VDDH/VPOS/VEE/VNEG` -> `V3P3` -> sleep).
    pub fn powerDown(self: *Driver) Error!void {
        if (self.state == .uninitialized or self.state == .sleep) return;

        // Step 1: Isolate VCOM before turning off HV rails.
        try self.vcom_ctrl.setLow();
        // Step 2: De-assert PWRUP and write STANDBY so hardware runs DWNSEQ0.
        try self.pwrup.setLow();
        try self.writeReg(.enable, enable_bits.standby | enable_bits.v3p3_en);

        // Step 3: Wait for HV rails to discharge cleanly within bounded timeout.
        const start_ms = self.clock.nowMs();
        while (true) {
            const pg = PgStatus{ .raw = try self.readReg(.pg) };
            if (!pg.anyHvActive()) break;
            if (self.clock.nowMs() - start_ms >= self.config.discharge_timeout_ms) break;
            self.clock.delayMs(self.config.pg_poll_interval_ms);
        }

        // Step 4: Turn off 3.3V panel logic rail and place PMIC into sleep.
        try self.writeReg(.enable, 0x00);
        try self.wakeup.setLow();
        self.state = .sleep;
    }

    /// Best-effort fail-safe HV shutdown (never fails; always drives pins low).
    pub fn emergencyShutdown(self: *Driver) void {
        self.vcom_ctrl.setLow() catch {};
        self.pwrup.setLow() catch {};
        self.writeReg(.enable, enable_bits.standby) catch {};
        self.writeReg(.enable, 0x00) catch {};
        self.wakeup.setLow() catch {};
        self.state = .faulted;
    }

    /// Trigger a thermistor ADC conversion and read signed die/panel temperature in °C.
    pub fn readTemperatureC(self: *Driver) Error!i8 {
        if (self.state == .uninitialized) return error.NotInitialized;
        const was_asleep = (self.state == .sleep);
        if (was_asleep) try self.wakeToStandby();
        errdefer if (was_asleep) {
            self.wakeup.setLow() catch {};
            self.state = .sleep;
        };

        try self.writeReg(.tmst1, tmst1_bits.read_therm);
        const start_ms = self.clock.nowMs();
        while (true) {
            const st = try self.readReg(.tmst1);
            if ((st & tmst1_bits.conv_end) != 0) break;
            if (self.clock.nowMs() - start_ms >= self.config.temp_timeout_ms) {
                return error.TempConversionTimeout;
            }
            self.clock.delayMs(1);
        }

        const raw_temp = try self.readReg(.tmst_value);
        if (was_asleep) {
            try self.wakeup.setLow();
            self.state = .sleep;
        }
        return @bitCast(raw_temp);
    }

    /// Read `PG`, `INT1`, and `INT2` status registers and cache `last_fault`.
    pub fn checkFaults(self: *Driver) Error!FaultStatus {
        if (self.state == .uninitialized) return error.NotInitialized;
        const status = FaultStatus{
            .pg = .{ .raw = try self.readReg(.pg) },
            .int1 = try self.readReg(.int1),
            .int2 = try self.readReg(.int2),
        };
        self.last_fault = status;
        return status;
    }

    /// Verify both hardware `EPD_PWRGOOD` pin and I2C `PG` register report healthy rails.
    pub fn isPowerGood(self: *Driver) Error!bool {
        if (self.state != .active) return false;
        const pin_ok = try self.pwrgood.readBool();
        const pg = PgStatus{ .raw = try self.readReg(.pg) };
        return pin_ok and pg.allHvGood();
    }

    fn wakeToStandby(self: *Driver) Error!void {
        try self.wakeup.setHigh();
        self.clock.delayMs(self.config.wakeup_settle_ms);
        self.state = .standby;
    }

    fn writeReg(self: *Driver, reg: Reg, val: u8) bus.I2cError!void {
        return self.i2c.writeReg(self.config.addr, @backingInt(reg), val);
    }

    fn readReg(self: *Driver, reg: Reg) bus.I2cError!u8 {
        return self.i2c.readReg(self.config.addr, @backingInt(reg));
    }

    fn classifyFault(faults: FaultStatus) Error {
        if (faults.hasThermalShutdown()) return error.ThermalShutdown;
        if (faults.hasVcomFault()) return error.VcomFault;
        return error.UndervoltageFault;
    }
};

const TestHarness = struct {
    log: mock_bus.EventLog = .{},
    clk: mock_bus.MockClock = .{},
    i2c: mock_bus.MockI2c = .{},
    wakeup: mock_bus.MockGpio = .{ .id = 1 },
    pwrup: mock_bus.MockGpio = .{ .id = 2 },
    vcom_ctrl: mock_bus.MockGpio = .{ .id = 3 },
    pwrgood: mock_bus.MockGpio = .{ .id = 4 },

    fn setup(self: *TestHarness) *mock_bus.I2cDevice {
        self.clk.log = &self.log;
        self.i2c.log = &self.log;
        self.i2c.clock = &self.clk;
        self.wakeup.log = &self.log;
        self.wakeup.clock = &self.clk;
        self.pwrup.log = &self.log;
        self.pwrup.clock = &self.clk;
        self.vcom_ctrl.log = &self.log;
        self.vcom_ctrl.clock = &self.clk;
        self.pwrgood.log = &self.log;
        self.pwrgood.clock = &self.clk;

        const dev = self.i2c.addDevice(default_addr);
        dev.regs[@backingInt(Reg.revid)] = 0x65;
        dev.read_clear_mask[@backingInt(Reg.int1)] = 0xFF;
        dev.read_clear_mask[@backingInt(Reg.int2)] = 0xFF;
        dev.on_write = onRegWrite;
        return dev;
    }

    fn driver(self: *TestHarness, cfg: Config) Driver {
        return .{
            .i2c = self.i2c.interface(),
            .wakeup = self.wakeup.interface(),
            .pwrup = self.pwrup.interface(),
            .vcom_ctrl = self.vcom_ctrl.interface(),
            .pwrgood = self.pwrgood.interface(),
            .clock = self.clk.interface(),
            .config = cfg,
        };
    }

    fn onRegWrite(dev: *mock_bus.I2cDevice, reg: u8, val: u8) void {
        if (reg == @backingInt(Reg.enable)) {
            if ((val & enable_bits.active) != 0) {
                dev.regs[@backingInt(Reg.pg)] = PgStatus.hv_mask;
            } else {
                dev.regs[@backingInt(Reg.pg)] = 0x00;
            }
        } else if (reg == @backingInt(Reg.tmst1) and (val & tmst1_bits.read_therm) != 0) {
            dev.regs[@backingInt(Reg.tmst1)] = tmst1_bits.conv_end;
        }
    }
};

test "tps651851 enforces strict VNEG/VEE/VPOS/VDDH power-up and reverse power-down order" {
    var h = TestHarness{};
    const dev = h.setup();
    h.pwrgood.setReadSequence(&.{ false, true });

    var drv = h.driver(.{});
    try drv.init();
    try std.testing.expectEqual(@as(u8, 0x65), drv.rev_id);
    try std.testing.expectEqual(@as(u8, 0xE4), dev.regs[@backingInt(Reg.upseq0)]);
    try std.testing.expectEqual(@as(u8, 0x1B), dev.regs[@backingInt(Reg.dwnseq0)]);
    try std.testing.expectEqual(PowerState.sleep, drv.state);

    // Must refuse HV power-up before barcode VCOM calibration is programmed.
    try std.testing.expectError(error.VcomNotCalibrated, drv.powerUp());

    const actual_vcom = try drv.setVcomMv(1650);
    try std.testing.expectEqual(@as(u16, 1650), actual_vcom);
    try std.testing.expectEqual(@as(u8, 165), dev.regs[@backingInt(Reg.vcom1)]);
    try std.testing.expectEqual(@as(u8, 0), dev.regs[@backingInt(Reg.vcom2)] & 1);

    h.log.clear();
    try drv.powerUp();
    try std.testing.expectEqual(PowerState.active, drv.state);
    try std.testing.expect(try drv.isPowerGood());

    // Verify exact chronological order: WAKEUP -> V3P3 ENABLE -> PWRUP -> VCOM_CTRL.
    const idx_wake = h.log.findGpioWrite(0, 1, true).?;
    const idx_v3p3 = h.log.findI2cWrite(idx_wake, default_addr, @backingInt(Reg.enable)).?;
    const idx_pwrup = h.log.findGpioWrite(idx_v3p3, 2, true).?;
    const idx_vcom = h.log.findGpioWrite(idx_pwrup, 3, true).?;
    try std.testing.expect(idx_wake < idx_v3p3);
    try std.testing.expect(idx_v3p3 < idx_pwrup);
    try std.testing.expect(idx_pwrup < idx_vcom);

    // Verify exact reverse power-down order: VCOM_CTRL low -> PWRUP low -> STANDBY -> WAKEUP low.
    h.log.clear();
    try drv.powerDown();
    try std.testing.expectEqual(PowerState.sleep, drv.state);
    const d_vcom = h.log.findGpioWrite(0, 3, false).?;
    const d_pwrup = h.log.findGpioWrite(d_vcom, 2, false).?;
    const d_stdby = h.log.findI2cWrite(d_pwrup, default_addr, @backingInt(Reg.enable)).?;
    const d_wake = h.log.findGpioWrite(d_stdby, 1, false).?;
    try std.testing.expect(d_vcom < d_pwrup);
    try std.testing.expect(d_pwrup < d_stdby);
    try std.testing.expect(d_stdby < d_wake);
}

test "tps651851 validates 9-bit VCOM bounds and barcode calibration clamp" {
    var h = TestHarness{};
    const dev = h.setup();
    var drv = h.driver(.{ .vcom_limits = .{ .min_mv = 1000, .max_mv = 3000 } });
    try drv.init();

    // Out-of-window values must be rejected.
    try std.testing.expectError(error.VcomOutOfRange, drv.setVcomMv(0));
    try std.testing.expectError(error.VcomOutOfRange, drv.setVcomMv(999));
    try std.testing.expectError(error.VcomOutOfRange, drv.setVcomMv(3001));
    try std.testing.expectError(error.VcomOutOfRange, drv.setVcomMv(5120));

    // Clamped helper brings out-of-window values into [1000, 3000].
    try std.testing.expectEqual(@as(u16, 1000), try drv.setVcomClampedMv(200));
    try std.testing.expectEqual(@as(u16, 3000), try drv.setVcomClampedMv(4800));
    // 3000 mV = 300 steps = 0x12C -> VCOM1=0x2C, VCOM2[0]=1.
    try std.testing.expectEqual(@as(u8, 0x2C), dev.regs[@backingInt(Reg.vcom1)]);
    try std.testing.expectEqual(@as(u8, 1), dev.regs[@backingInt(Reg.vcom2)] & 1);

    // 9-bit max check: 5110 mV -> 511 steps (0x1FF).
    const max_code = try encodeVcom(5110);
    try std.testing.expectEqual(@as(u8, 0xFF), max_code.vcom1);
    try std.testing.expectEqual(@as(u1, 1), max_code.vcom2_bit0);
    try std.testing.expectError(error.VcomOutOfRange, encodeVcom(5111));
}

test "tps651851 aborts and safely shuts down HV rails on PG timeout or thermal/UV fault" {
    var h = TestHarness{};
    const dev = h.setup();
    var drv = h.driver(.{ .pg_timeout_ms = 10, .pg_poll_interval_ms = 2 });
    try drv.init();
    _ = try drv.setVcomMv(1800);

    // Case 1: PG pin never asserts -> PowerGoodTimeout + emergency shutdown leaves all pins LOW.
    h.pwrgood.state = false;
    try std.testing.expectError(error.PowerGoodTimeout, drv.powerUp());
    try std.testing.expectEqual(PowerState.faulted, drv.state);
    try std.testing.expect(!h.vcom_ctrl.state);
    try std.testing.expect(!h.pwrup.state);
    try std.testing.expect(!h.wakeup.state);

    // Case 2: Undervoltage fault reported in INT2 during powerUp -> abort immediately.
    dev.on_write = struct {
        fn hook(d: *mock_bus.I2cDevice, reg: u8, val: u8) void {
            if (reg == @backingInt(Reg.enable) and (val & enable_bits.active) != 0) {
                d.regs[@backingInt(Reg.int2)] = FaultStatus.int2_vneg_uv;
            }
        }
    }.hook;
    h.pwrgood.state = true;
    try std.testing.expectError(error.UndervoltageFault, drv.powerUp());
    try std.testing.expectEqual(PowerState.faulted, drv.state);
    try std.testing.expect(!h.vcom_ctrl.state);
    try std.testing.expect(!h.pwrup.state);

    // Case 3: Thermal shutdown fault in INT1.
    dev.on_write = struct {
        fn hook(d: *mock_bus.I2cDevice, reg: u8, val: u8) void {
            if (reg == @backingInt(Reg.enable) and (val & enable_bits.active) != 0) {
                d.regs[@backingInt(Reg.int1)] = FaultStatus.int1_tsd;
            }
        }
    }.hook;
    try std.testing.expectError(error.ThermalShutdown, drv.powerUp());
    try std.testing.expect(!h.pwrup.state);
}

test "tps651851 rejects invalid sequences and reads signed die temperature" {
    var h = TestHarness{};
    const dev = h.setup();

    // Reversed power-up sequence must be rejected at init.
    var bad = h.driver(.{ .up_seq = RailSequence.strict_power_down });
    try std.testing.expectError(error.InvalidSequence, bad.init());

    var drv = h.driver(.{});
    try drv.init();

    // Positive temperature (+24 C).
    dev.regs[@backingInt(Reg.tmst_value)] = 24;
    try std.testing.expectEqual(@as(i8, 24), try drv.readTemperatureC());
    try std.testing.expectEqual(PowerState.sleep, drv.state);

    // Negative temperature (-5 C in two's complement = 0xFB).
    dev.regs[@backingInt(Reg.tmst_value)] = @bitCast(@as(i8, -5));
    try std.testing.expectEqual(@as(i8, -5), try drv.readTemperatureC());
}

test "tps651851 rejects invalid REVID and aborts on VCOM fault" {
    var h = TestHarness{};
    const dev = h.setup();
    dev.regs[@backingInt(Reg.revid)] = 0xFF;
    var bad_id = h.driver(.{});
    try std.testing.expectError(error.InvalidDeviceId, bad_id.init());

    dev.regs[@backingInt(Reg.revid)] = 0x65;
    var drv = h.driver(.{});
    try drv.init();
    _ = try drv.setVcomMv(1600);

    dev.on_write = struct {
        fn hook(d: *mock_bus.I2cDevice, reg: u8, val: u8) void {
            if (reg == @backingInt(Reg.enable) and (val & enable_bits.active) != 0) {
                d.regs[@backingInt(Reg.int2)] = FaultStatus.int2_vcomf;
            }
        }
    }.hook;
    h.pwrgood.state = true;
    try std.testing.expectError(error.VcomFault, drv.powerUp());
    try std.testing.expectEqual(PowerState.faulted, drv.state);
    try std.testing.expect(!h.vcom_ctrl.state);
    try std.testing.expect(!h.pwrup.state);
}

test "encodeVcom handles boundary and maxInt magnitudes safely" {
    const zero = try encodeVcom(0);
    try std.testing.expectEqual(@as(u8, 0), zero.vcom1);
    try std.testing.expectEqual(@as(u8, 0), zero.vcom2_bit0);
    try std.testing.expectEqual(@as(u16, 0), zero.quantized_mv);
    const max_valid = try encodeVcom(vcom_hw_max_mv);
    try std.testing.expectEqual(@as(u8, 0xFF), max_valid.vcom1);
    try std.testing.expectEqual(@as(u1, 1), max_valid.vcom2_bit0);
    try std.testing.expectEqual(@as(u16, 5110), max_valid.quantized_mv);
    try std.testing.expectError(Error.VcomOutOfRange, encodeVcom(std.math.maxInt(u16)));
}
