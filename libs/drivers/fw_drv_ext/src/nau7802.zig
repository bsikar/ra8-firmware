//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding, zero-heap NAU7802 24-bit dual-channel I2C load-cell / scale ADC driver.
//!
//! Features:
//!   - Full `PU_CTRL` reset and power-up readiness polling (`RR`, `PUD`, `PUR`, `PUA`, `AVDDS`, `CS`)
//!   - Typed LDO voltage (`2.4V..4.5V`), PGA gain (`1x..128x`), sample rate (`10..320 SPS`),
//!     and dual-channel (`Ch1`/`Ch2`) selection
//!   - Internal, offset, and gain calibration with bounded polling and `CAL_ERR` detection
//!   - Signed 24-bit two's-complement conversion (`ADCO_B2..B0`)
//!   - Optional tare, scale factor (`counts_per_unit`), EMA flow rate, and stale-reading tracking

const std = @import("std");
const bus = @import("bus.zig");

/// Fixed 7-bit I2C address of the Nuvoton NAU7802.
pub const default_addr: u7 = 0x2A;

/// NAU7802 register addresses.
pub const Reg = struct {
    pub const pu_ctrl: u8 = 0x00;
    pub const ctrl1: u8 = 0x01;
    pub const ctrl2: u8 = 0x02;
    pub const ocal1_b2: u8 = 0x03;
    pub const ocal1_b1: u8 = 0x04;
    pub const ocal1_b0: u8 = 0x05;
    pub const gcal1_b3: u8 = 0x06;
    pub const gcal1_b2: u8 = 0x07;
    pub const gcal1_b1: u8 = 0x08;
    pub const gcal1_b0: u8 = 0x09;
    pub const ocal2_b2: u8 = 0x0A;
    pub const ocal2_b1: u8 = 0x0B;
    pub const ocal2_b0: u8 = 0x0C;
    pub const gcal2_b3: u8 = 0x0D;
    pub const gcal2_b2: u8 = 0x0E;
    pub const gcal2_b1: u8 = 0x0F;
    pub const gcal2_b0: u8 = 0x10;
    pub const i2c_ctrl: u8 = 0x11;
    pub const adco_b2: u8 = 0x12;
    pub const adco_b1: u8 = 0x13;
    pub const adco_b0: u8 = 0x14;
    pub const adc_reg: u8 = 0x15;
    pub const otp_b1: u8 = 0x16;
    pub const pga: u8 = 0x1B;
    pub const pwr_ctrl: u8 = 0x1C;
    pub const revision_id: u8 = 0x1F;
};

/// `PU_CTRL` (0x00) bit masks.
pub const PuCtrl = struct {
    pub const rr: u8 = 1 << 0; // Register reset
    pub const pud: u8 = 1 << 1; // Power-up digital
    pub const pua: u8 = 1 << 2; // Power-up analog
    pub const pur: u8 = 1 << 3; // Power-up ready (RO)
    pub const cs: u8 = 1 << 4; // Cycle start
    pub const cr: u8 = 1 << 5; // Cycle ready / data ready (RO)
    pub const oscs: u8 = 1 << 6; // System clock source (0=internal, 1=external)
    pub const avdds: u8 = 1 << 7; // AVDD source (0=pin, 1=internal LDO)
};

/// `CTRL2` (0x02) bit masks.
pub const Ctrl2 = struct {
    pub const calmod_mask: u8 = 0x03;
    pub const cals: u8 = 1 << 2; // Start calibration (clears on finish)
    pub const cal_err: u8 = 1 << 3; // Calibration error status (RO)
    pub const crs_shift: u3 = 4; // Conversion rate bits [6:4]
    pub const chs: u8 = 1 << 7; // Channel select (0=Ch1, 1=Ch2)
};

/// Internal LDO output voltage (`CTRL1[5:3]`, per NAU7802 datasheet Table 11).
pub const LdoVoltage = enum(u3) {
    v4_5 = 0b000,
    v4_2 = 0b001,
    v3_9 = 0b010,
    v3_6 = 0b011,
    v3_3 = 0b100,
    v3_0 = 0b101,
    v2_7 = 0b110,
    v2_4 = 0b111,
};

/// Programmable gain amplifier multiplier (`CTRL1[2:0]`).
pub const PgaGain = enum(u3) {
    x1 = 0b000,
    x2 = 0b001,
    x4 = 0b010,
    x8 = 0b011,
    x16 = 0b100,
    x32 = 0b101,
    x64 = 0b110,
    x128 = 0b111,
};

/// Conversion sample rate (`CTRL2[6:4]`).
pub const SampleRate = enum(u3) {
    sps10 = 0b000,
    sps20 = 0b001,
    sps40 = 0b010,
    sps80 = 0b011,
    sps320 = 0b111,
};

/// Differential analog input channel (`CTRL2[7]`).
pub const Channel = enum(u1) {
    ch1 = 0,
    ch2 = 1,
};

/// Calibration mode (`CTRL2[1:0]`).
pub const CalMode = enum(u2) {
    internal = 0b00,
    offset = 0b10,
    gain = 0b11,
};

pub const Error = bus.BusError || bus.GpioError || error{
    PowerUpTimeout,
    CalibrationTimeout,
    CalibrationFailed,
    NotInitialized,
    NotReady,
    InvalidScale,
};

/// NAU7802 driver configuration.
pub const Config = struct {
    addr: u7 = default_addr,
    use_internal_ldo: bool = true,
    ldo: LdoVoltage = .v3_0,
    gain: PgaGain = .x128,
    sample_rate: SampleRate = .sps80,
    channel: Channel = .ch1,
    initial_cal_mode: CalMode = .internal,
    power_up_poll_limit: u32 = 64,
    cal_poll_limit: u32 = 128,
    /// ADC counts per engineering unit (e.g. counts per gram).
    counts_per_unit: f32 = 1000.0,
    /// EMA smoothing factor (0..1] for derived flow rate (units/s).
    flow_ema_alpha: f32 = 0.35,
    /// Weight delta threshold (in engineering units) below which reading is marked stable.
    stability_band: f32 = 0.15,
    /// Reading freshness timeout in milliseconds for `currentReading()`.
    stale_timeout_ms: u32 = 1500,
};

/// Scaled weight / force measurement sample with flow-rate estimate.
pub const ScaleSample = struct {
    raw_counts: i32 = 0,
    value: f32 = 0.0,
    rate_per_s: f32 = 0.0,
    timestamp_ms: u32 = 0,
    is_stable: bool = true,
};

/// Sign-extend a 3-byte big-endian 24-bit two's-complement ADC output into `i32`.
pub fn decodeSigned24(bytes: [3]u8) i32 {
    const raw_u24: u32 = (@as(u32, bytes[0]) << 16) |
        (@as(u32, bytes[1]) << 8) |
        @as(u32, bytes[2]);
    if ((raw_u24 & 0x0080_0000) != 0) {
        return @bitCast(raw_u24 | 0xFF00_0000);
    }
    return @intCast(raw_u24);
}

/// Encode `CTRL1` byte from LDO voltage and PGA gain.
pub fn encodeCtrl1(ldo: LdoVoltage, gain: PgaGain) u8 {
    return (@as(u8, @backingInt(ldo)) << 3) | @as(u8, @backingInt(gain));
}

/// Encode `CTRL2` byte from channel, sample rate, calibration mode, and optional CALS start bit.
pub fn encodeCtrl2(channel: Channel, sps: SampleRate, cal_mode: CalMode, start_cal: bool) u8 {
    var val: u8 = (@as(u8, @backingInt(channel)) << 7) |
        (@as(u8, @backingInt(sps)) << Ctrl2.crs_shift) |
        @as(u8, @backingInt(cal_mode));
    if (start_cal) val |= Ctrl2.cals;
    return val;
}

/// Stateful NAU7802 24-bit load-cell ADC driver.
pub const Nau7802 = struct {
    i2c: bus.I2cBus,
    cfg: Config = .{},
    drdy_pin: ?bus.GpioPin = null,
    clock: ?bus.Clock = null,
    initialized: bool = false,

    tare_counts: i32 = 0,
    last_raw_counts: i32 = 0,
    prev_value: f32 = 0.0,
    prev_ts_ms: u32 = 0,
    has_prev: bool = false,
    rate_ema: f32 = 0.0,
    last_sample: ?ScaleSample = null,
    sample_count: u32 = 0,

    pub fn init(i2c: bus.I2cBus, cfg: Config) Nau7802 {
        return .{ .i2c = i2c, .cfg = cfg };
    }

    pub fn initWithPins(
        i2c: bus.I2cBus,
        drdy_pin: ?bus.GpioPin,
        clock: ?bus.Clock,
        cfg: Config,
    ) Nau7802 {
        return .{
            .i2c = i2c,
            .cfg = cfg,
            .drdy_pin = drdy_pin,
            .clock = clock,
        };
    }

    /// Execute the full NAU7802 power-up, LDO/PGA/SPS configuration, calibration,
    /// and continuous-conversion startup sequence.
    pub fn begin(self: *Nau7802) Error!void {
        self.initialized = false;

        // 1. Assert register reset (RR), then release reset and power up digital logic (PUD).
        try self.i2c.writeReg8(self.cfg.addr, Reg.pu_ctrl, PuCtrl.rr);
        if (self.clock) |clk| clk.delayMs(1);
        try self.i2c.writeReg8(self.cfg.addr, Reg.pu_ctrl, PuCtrl.pud);

        // 2. Poll PUR (Power-Up Ready) with bounded iterations.
        var ready = false;
        var tries: u32 = 0;
        while (tries < self.cfg.power_up_poll_limit) : (tries += 1) {
            const pu = try self.i2c.readReg8(self.cfg.addr, Reg.pu_ctrl);
            if ((pu & PuCtrl.pur) != 0) {
                ready = true;
                break;
            }
            if (self.clock) |clk| clk.delayMs(1);
        }
        if (!ready) return error.PowerUpTimeout;

        // 3. Power up analog domain (PUA) and optional internal LDO (AVDDS).
        const base_pu: u8 = PuCtrl.pud | PuCtrl.pua | (if (self.cfg.use_internal_ldo) PuCtrl.avdds else 0);
        try self.i2c.writeReg8(self.cfg.addr, Reg.pu_ctrl, base_pu);

        // 4. Configure LDO voltage & PGA gain (`CTRL1`), plus channel & sample rate (`CTRL2`).
        try self.i2c.writeReg8(self.cfg.addr, Reg.ctrl1, encodeCtrl1(self.cfg.ldo, self.cfg.gain));
        try self.i2c.writeReg8(
            self.cfg.addr,
            Reg.ctrl2,
            encodeCtrl2(self.cfg.channel, self.cfg.sample_rate, self.cfg.initial_cal_mode, false),
        );

        // 5. Run calibration and verify zero CAL_ERR.
        try self.calibrate(self.cfg.initial_cal_mode);

        // 6. Start continuous conversions (CS).
        try self.i2c.writeReg8(self.cfg.addr, Reg.pu_ctrl, base_pu | PuCtrl.cs);
        self.initialized = true;
    }

    /// Put the NAU7802 into low-power shutdown (`PUA=0, PUD=0, CS=0`).
    pub fn powerDown(self: *Nau7802) Error!void {
        try self.i2c.writeReg8(self.cfg.addr, Reg.pu_ctrl, 0x00);
        self.initialized = false;
    }

    /// Run internal, system offset, or system gain calibration and poll until completion.
    pub fn calibrate(self: *Nau7802, mode: CalMode) Error!void {
        const ctrl2_val = encodeCtrl2(self.cfg.channel, self.cfg.sample_rate, mode, true);
        try self.i2c.writeReg8(self.cfg.addr, Reg.ctrl2, ctrl2_val);

        var tries: u32 = 0;
        while (tries < self.cfg.cal_poll_limit) : (tries += 1) {
            const c2 = try self.i2c.readReg8(self.cfg.addr, Reg.ctrl2);
            if ((c2 & Ctrl2.cals) == 0) {
                if ((c2 & Ctrl2.cal_err) != 0) return error.CalibrationFailed;
                return;
            }
            if (self.clock) |clk| clk.delayMs(1);
        }
        return error.CalibrationTimeout;
    }

    /// Update PGA gain in `CTRL1`.
    pub fn setGain(self: *Nau7802, gain: PgaGain) Error!void {
        self.cfg.gain = gain;
        try self.i2c.writeReg8(self.cfg.addr, Reg.ctrl1, encodeCtrl1(self.cfg.ldo, self.cfg.gain));
    }

    /// Update internal LDO voltage in `CTRL1`.
    pub fn setLdo(self: *Nau7802, ldo: LdoVoltage) Error!void {
        self.cfg.ldo = ldo;
        try self.i2c.writeReg8(self.cfg.addr, Reg.ctrl1, encodeCtrl1(self.cfg.ldo, self.cfg.gain));
    }

    /// Update conversion sample rate in `CTRL2`.
    pub fn setSampleRate(self: *Nau7802, sps: SampleRate) Error!void {
        self.cfg.sample_rate = sps;
        try self.i2c.writeReg8(
            self.cfg.addr,
            Reg.ctrl2,
            encodeCtrl2(self.cfg.channel, self.cfg.sample_rate, .internal, false),
        );
    }

    /// Switch between differential input channels (`ch1` / `ch2`).
    pub fn selectChannel(self: *Nau7802, ch: Channel) Error!void {
        self.cfg.channel = ch;
        try self.i2c.writeReg8(
            self.cfg.addr,
            Reg.ctrl2,
            encodeCtrl2(self.cfg.channel, self.cfg.sample_rate, .internal, false),
        );
    }

    /// Read silicon revision register (`0x1F`, low nibble is `0x0F` on NAU7802).
    pub fn readRevision(self: *const Nau7802) Error!u8 {
        return try self.i2c.readReg8(self.cfg.addr, Reg.revision_id);
    }

    /// Return true when a new 24-bit conversion result is ready to read.
    /// Uses `drdy_pin` if provided (active-high DRDY), otherwise polls `PU_CTRL.CR`.
    pub fn isDataReady(self: *const Nau7802) Error!bool {
        if (self.drdy_pin) |pin| {
            return try pin.isHigh();
        }
        const pu = try self.i2c.readReg8(self.cfg.addr, Reg.pu_ctrl);
        return (pu & PuCtrl.cr) != 0;
    }

    /// Unconditionally read the 24-bit signed conversion result (`ADCO_B2..B0`).
    pub fn readRaw(self: *const Nau7802) Error!i32 {
        if (!self.initialized) return error.NotInitialized;
        var raw_buf: [3]u8 = undefined;
        try self.i2c.readBytes(self.cfg.addr, Reg.adco_b2, &raw_buf);
        return decodeSigned24(raw_buf);
    }

    /// Poll readiness and read a 24-bit signed sample if ready, or return `null`.
    pub fn pollRaw(self: *const Nau7802) Error!?i32 {
        if (!self.initialized) return error.NotInitialized;
        if (!try self.isDataReady()) return null;
        return try self.readRaw();
    }

    /// Zero the tare offset using the most recently ingested raw count.
    pub fn tare(self: *Nau7802) void {
        self.tareTo(self.last_raw_counts);
    }

    /// Explicitly set the tare offset to `raw_counts`.
    pub fn tareTo(self: *Nau7802, raw_counts: i32) void {
        self.tare_counts = raw_counts;
        self.has_prev = false;
        self.rate_ema = 0.0;
        if (self.last_sample) |*s| {
            s.value = 0.0;
            s.rate_per_s = 0.0;
        }
    }

    /// Update scale factor (`counts_per_unit`). Must be finite and strictly positive.
    pub fn setScale(self: *Nau7802, counts_per_unit: f32) Error!void {
        if (!std.math.isFinite(counts_per_unit) or counts_per_unit <= 0.0) {
            return error.InvalidScale;
        }
        self.cfg.counts_per_unit = counts_per_unit;
    }

    /// Convert a raw signed 24-bit count to engineering units using current tare and scale.
    pub fn rawToUnits(self: *const Nau7802, raw: i32) f32 {
        const div = if (std.math.isFinite(self.cfg.counts_per_unit) and self.cfg.counts_per_unit > 0.001)
            self.cfg.counts_per_unit
        else
            1000.0;
        return @as(f32, @floatFromInt(raw - self.tare_counts)) / div;
    }

    /// Ingest a raw ADC sample and compute scaled value, flow-rate EMA, and stability flag.
    pub fn ingestRaw(self: *Nau7802, raw: i32, now_ms: u32) ScaleSample {
        self.last_raw_counts = raw;
        const val = self.rawToUnits(raw);

        var is_stable = true;
        if (self.has_prev) {
            const dt_ms = now_ms -% self.prev_ts_ms;
            if (dt_ms > 0 and dt_ms < 5_000) {
                const dv = val - self.prev_value;
                const inst_rate = dv / (@as(f32, @floatFromInt(dt_ms)) / 1000.0);
                const alpha = std.math.clamp(self.cfg.flow_ema_alpha, 0.0, 1.0);
                self.rate_ema = (alpha * inst_rate) + ((1.0 - alpha) * self.rate_ema);
                is_stable = @abs(dv) <= self.cfg.stability_band;
            }
        }
        self.prev_value = val;
        self.prev_ts_ms = now_ms;
        self.has_prev = true;
        self.sample_count +%= 1;

        const sample = ScaleSample{
            .raw_counts = raw,
            .value = val,
            .rate_per_s = self.rate_ema,
            .timestamp_ms = now_ms,
            .is_stable = is_stable,
        };
        self.last_sample = sample;
        return sample;
    }

    /// Poll hardware and return a fresh `ScaleSample` when data is ready.
    pub fn pollSample(self: *Nau7802, now_ms: u32) Error!?ScaleSample {
        const raw = (try self.pollRaw()) orelse return null;
        return self.ingestRaw(raw, now_ms);
    }

    /// Return the last reading if it is within `stale_timeout_ms` of `now_ms`.
    pub fn currentSample(self: *const Nau7802, now_ms: u32) ?ScaleSample {
        const s = self.last_sample orelse return null;
        if ((now_ms -% s.timestamp_ms) > self.cfg.stale_timeout_ms) return null;
        return s;
    }
};

// ============================================================================
// Host Unit Tests (Mock I2C + Power-Up, Calibration, 24-bit Signed, Tare/Flow)
// ============================================================================

const MockNau7802 = struct {
    pu_ctrl: u8 = 0,
    ctrl1: u8 = 0,
    ctrl2: u8 = 0,
    revision: u8 = 0x0F,
    adc_bytes: [3]u8 = .{ 0, 0, 0 },
    pur_delay_reads: u32 = 2,
    cal_delay_reads: u32 = 2,
    pur_reads: u32 = 0,
    cal_reads: u32 = 0,
    force_cal_err: bool = false,
    never_pur: bool = false,
    data_ready: bool = true,
    cal_modes_seen: u32 = 0,
    last_cal_mode: u2 = 0,
    drdy_high: bool = true,

    fn i2cWrite(ctx: *anyopaque, addr: u7, data: []const u8) bus.BusError!void {
        const self: *@This() = @ptrCast(@alignCast(ctx));
        if (addr != default_addr or data.len < 2) return error.Nack;
        switch (data[0]) {
            Reg.pu_ctrl => {
                self.pu_ctrl = data[1];
                if ((data[1] & PuCtrl.rr) != 0) {
                    self.ctrl1 = 0;
                    self.ctrl2 = 0;
                    self.pur_reads = 0;
                }
            },
            Reg.ctrl1 => self.ctrl1 = data[1],
            Reg.ctrl2 => {
                self.ctrl2 = data[1];
                if ((data[1] & Ctrl2.cals) != 0) {
                    self.cal_reads = 0;
                    self.cal_modes_seen += 1;
                    self.last_cal_mode = @truncate(data[1] & Ctrl2.calmod_mask);
                }
            },
            else => {},
        }
    }

    fn i2cRead(_: *anyopaque, _: u7, _: []u8) bus.BusError!void {
        return error.Nack;
    }

    fn i2cWriteRead(ctx: *anyopaque, addr: u7, tx: []const u8, rx: []u8) bus.BusError!void {
        const self: *@This() = @ptrCast(@alignCast(ctx));
        if (addr != default_addr or tx.len != 1) return error.Nack;
        switch (tx[0]) {
            Reg.pu_ctrl => {
                var v = self.pu_ctrl;
                if (!self.never_pur and (v & PuCtrl.pud) != 0) {
                    self.pur_reads += 1;
                    if (self.pur_reads >= self.pur_delay_reads) {
                        v |= PuCtrl.pur;
                    }
                }
                if (self.data_ready and (v & PuCtrl.cs) != 0) {
                    v |= PuCtrl.cr;
                }
                rx[0] = v;
            },
            Reg.ctrl1 => rx[0] = self.ctrl1,
            Reg.ctrl2 => {
                var v = self.ctrl2;
                if ((v & Ctrl2.cals) != 0) {
                    self.cal_reads += 1;
                    if (self.cal_reads >= self.cal_delay_reads) {
                        v &= ~Ctrl2.cals;
                        if (self.force_cal_err) v |= Ctrl2.cal_err;
                        self.ctrl2 = v;
                    }
                }
                rx[0] = v;
            },
            Reg.adco_b2 => {
                if (rx.len != 3) return error.InvalidLength;
                @memcpy(rx, &self.adc_bytes);
            },
            Reg.revision_id => rx[0] = self.revision,
            else => return error.Nack,
        }
    }

    fn drdyRead(ctx: *anyopaque) bus.GpioError!bus.GpioLevel {
        const self: *@This() = @ptrCast(@alignCast(ctx));
        return if (self.drdy_high) .high else .low;
    }

    fn drdyWrite(_: *anyopaque, _: bus.GpioLevel) bus.GpioError!void {
        return error.UnsupportedMode;
    }

    fn i2c(self: *MockNau7802) bus.I2cBus {
        return .{ .ctx = @ptrCast(self), .vtable = &.{ .write = i2cWrite, .read = i2cRead, .writeRead = i2cWriteRead } };
    }

    fn drdyPin(self: *MockNau7802) bus.GpioPin {
        return .{ .ctx = @ptrCast(self), .vtable = &.{ .read = drdyRead, .write = drdyWrite } };
    }
};

test "NAU7802 decodeSigned24 handles full 24-bit signed boundaries" {
    try std.testing.expectEqual(@as(i32, 0), decodeSigned24(.{ 0x00, 0x00, 0x00 }));
    try std.testing.expectEqual(@as(i32, 1), decodeSigned24(.{ 0x00, 0x00, 0x01 }));
    try std.testing.expectEqual(@as(i32, 8_388_607), decodeSigned24(.{ 0x7F, 0xFF, 0xFF }));
    try std.testing.expectEqual(@as(i32, -8_388_608), decodeSigned24(.{ 0x80, 0x00, 0x00 }));
    try std.testing.expectEqual(@as(i32, -1), decodeSigned24(.{ 0xFF, 0xFF, 0xFF }));
    try std.testing.expectEqual(@as(i32, 36_000), decodeSigned24(.{ 0x00, 0x8C, 0xA0 }));
}

test "NAU7802 powers up, configures LDO/PGA/SPS, calibrates, tares, and estimates flow" {
    var mock = MockNau7802{};
    var drv = Nau7802.init(mock.i2c(), .{
        .ldo = .v3_0,
        .gain = .x128,
        .sample_rate = .sps80,
        .counts_per_unit = 1000.0,
    });

    try drv.begin();
    try std.testing.expect(drv.initialized);
    try std.testing.expectEqual(@as(u8, 0x0F), try drv.readRevision());
    try std.testing.expectEqual(encodeCtrl1(.v3_0, .x128), mock.ctrl1);
    try std.testing.expectEqual(@as(u32, 1), mock.cal_modes_seen);
    try std.testing.expectEqual(@as(u2, @backingInt(CalMode.internal)), mock.last_cal_mode);

    // Offset and gain calibration modes work cleanly.
    try drv.calibrate(.offset);
    try std.testing.expectEqual(@as(u2, @backingInt(CalMode.offset)), mock.last_cal_mode);
    try drv.calibrate(.gain);
    try std.testing.expectEqual(@as(u2, @backingInt(CalMode.gain)), mock.last_cal_mode);

    // Switch channel to Ch2 and back to Ch1.
    try drv.selectChannel(.ch2);
    try std.testing.expect((mock.ctrl2 & Ctrl2.chs) != 0);
    try drv.selectChannel(.ch1);
    try std.testing.expect((mock.ctrl2 & Ctrl2.chs) == 0);

    // Baseline tare at 10,000 counts (10.0 g cup).
    mock.adc_bytes = .{ 0x00, 0x27, 0x10 };
    _ = (try drv.pollSample(1_000)).?;
    drv.tare();

    // Add 18.0 g (+18,000 -> 28,000 counts) after 1.0 s.
    mock.adc_bytes = .{ 0x00, 0x6D, 0x60 };
    const s1 = (try drv.pollSample(2_000)).?;
    try std.testing.expectApproxEqAbs(@as(f32, 18.0), s1.value, 0.01);

    // Add 2.0 g over 1.0 s -> 20.0 g and positive flow EMA.
    mock.adc_bytes = .{ 0x00, 0x75, 0x30 };
    const s2 = (try drv.pollSample(3_000)).?;
    try std.testing.expectApproxEqAbs(@as(f32, 20.0), s2.value, 0.01);
    try std.testing.expect(s2.rate_per_s > 0.5);
    try std.testing.expect(drv.currentSample(3_500) != null);
    try std.testing.expect(drv.currentSample(6_000) == null);

    // Negative weight reading (cup removed: -5,000 counts relative to tare -> -5.0 g).
    mock.adc_bytes = .{ 0x00, 0x13, 0x88 }; // 5,000 - 10,000 = -5,000
    const s3 = (try drv.pollSample(4_000)).?;
    try std.testing.expectApproxEqAbs(@as(f32, -5.0), s3.value, 0.01);
}

test "NAU7802 handles power-up timeout, calibration failure, DRDY pin, and uninitialized guards" {
    var mock = MockNau7802{};
    var drv = Nau7802.initWithPins(mock.i2c(), mock.drdyPin(), null, .{ .power_up_poll_limit = 4 });

    try std.testing.expectError(error.NotInitialized, drv.readRaw());
    try std.testing.expectError(error.InvalidScale, drv.setScale(0.0));

    // Power-up timeout when PUR never asserts.
    mock.never_pur = true;
    try std.testing.expectError(error.PowerUpTimeout, drv.begin());

    // Calibration error detected when CAL_ERR bit sets.
    mock.never_pur = false;
    mock.force_cal_err = true;
    try std.testing.expectError(error.CalibrationFailed, drv.begin());

    // Recover cleanly and verify DRDY pin gates polling.
    mock.force_cal_err = false;
    try drv.begin();
    mock.drdy_high = false;
    try std.testing.expectEqual(@as(?i32, null), try drv.pollRaw());
    mock.drdy_high = true;
    mock.adc_bytes = .{ 0xFF, 0xFF, 0xF6 }; // -10
    try std.testing.expectEqual(@as(?i32, -10), try drv.pollRaw());

    try drv.powerDown();
    try std.testing.expect(!drv.initialized);
}

test "NAU7802 detects calibration timeout and updates LDO, PGA, and sample rate dynamically" {
    var mock = MockNau7802{ .cal_delay_reads = 20 };
    var drv = Nau7802.init(mock.i2c(), .{ .cal_poll_limit = 3 });
    try std.testing.expectError(error.CalibrationTimeout, drv.begin());

    mock.cal_delay_reads = 1;
    try drv.begin();
    try drv.setLdo(.v2_7);
    try drv.setGain(.x64);
    try std.testing.expectEqual(encodeCtrl1(.v2_7, .x64), mock.ctrl1);
    try drv.setSampleRate(.sps320);
    try std.testing.expectEqual(encodeCtrl2(.ch1, .sps320, .internal, false), mock.ctrl2);
    try drv.setScale(420.5);
    try std.testing.expectApproxEqAbs(@as(f32, 420.5), drv.cfg.counts_per_unit, 0.001);
}
