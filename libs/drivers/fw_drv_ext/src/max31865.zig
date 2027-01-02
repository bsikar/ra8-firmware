//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding, zero-heap MAX31865 SPI RTD-to-digital converter driver.
//!
//! Supports 2-wire, 3-wire, and 4-wire Pt100 / Pt1000 platinum RTDs with
//! configurable reference resistor (`R_REF`), 50/60 Hz notch filtering,
//! full IEC 60751 Callendar-Van Dusen conversion across positive and negative
//! temperatures, programmable high/low fault thresholds, hardware fault
//! classification and latch clear, and transient SPI error flagging.

const std = @import("std");
const bus = @import("bus.zig");

/// MAX31865 SPI register map (read address; OR with `write_mask` to write).
pub const Reg = struct {
    pub const config_rd: u8 = 0x00;
    pub const rtd_msb_rd: u8 = 0x01;
    pub const rtd_lsb_rd: u8 = 0x02;
    pub const high_fault_msb_rd: u8 = 0x03;
    pub const high_fault_lsb_rd: u8 = 0x04;
    pub const low_fault_msb_rd: u8 = 0x05;
    pub const low_fault_lsb_rd: u8 = 0x06;
    pub const fault_status_rd: u8 = 0x07;
    pub const write_mask: u8 = 0x80;
};

/// MAX31865 configuration register bits (reg 0x00 / 0x80).
pub const CfgBits = struct {
    pub const vbias_on: u8 = 1 << 7;
    pub const conv_auto: u8 = 1 << 6;
    pub const one_shot: u8 = 1 << 5;
    pub const three_wire: u8 = 1 << 4;
    pub const fault_cycle_auto: u8 = 0b01 << 2;
    pub const fault_cycle_manual_start: u8 = 0b10 << 2;
    pub const fault_cycle_manual_finish: u8 = 0b11 << 2;
    pub const fault_clear: u8 = 1 << 1;
    pub const filter_50hz: u8 = 1 << 0;
};

/// MAX31865 fault status register bits (reg 0x07).
pub const FaultBits = struct {
    pub const rtd_high_thresh: u8 = 1 << 7;
    pub const rtd_low_thresh: u8 = 1 << 6;
    pub const refin_high: u8 = 1 << 5;
    pub const refin_low: u8 = 1 << 4;
    pub const rtdin_low: u8 = 1 << 3;
    pub const over_under_volt: u8 = 1 << 2;
};

/// Wiring topology for the platinum RTD element.
pub const WireMode = enum(u2) {
    two_wire = 0,
    three_wire = 1,
    four_wire = 2,

    pub fn isThreeWire(self: WireMode) bool {
        return self == .three_wire;
    }
};

/// Classified RTD fault condition.
pub const FaultKind = enum(u8) {
    none = 0,
    open = 1,
    short = 2,
    out_of_range = 3,
    spi_fail = 4,
};

/// Decoded hardware fault status register (reg 0x07).
pub const FaultFlags = struct {
    rtd_high_thresh: bool = false,
    rtd_low_thresh: bool = false,
    refin_high: bool = false,
    refin_low: bool = false,
    rtdin_low: bool = false,
    over_under_volt: bool = false,

    pub fn fromByte(raw: u8) FaultFlags {
        return .{
            .rtd_high_thresh = (raw & FaultBits.rtd_high_thresh) != 0,
            .rtd_low_thresh = (raw & FaultBits.rtd_low_thresh) != 0,
            .refin_high = (raw & FaultBits.refin_high) != 0,
            .refin_low = (raw & FaultBits.refin_low) != 0,
            .rtdin_low = (raw & FaultBits.rtdin_low) != 0,
            .over_under_volt = (raw & FaultBits.over_under_volt) != 0,
        };
    }

    pub fn any(self: FaultFlags) bool {
        return self.rtd_high_thresh or self.rtd_low_thresh or
            self.refin_high or self.refin_low or
            self.rtdin_low or self.over_under_volt;
    }
};

pub const Error = bus.BusError || bus.GpioError || error{
    InvalidConfig,
};

/// MAX31865 driver configuration.
pub const Config = struct {
    /// Reference resistor in Ohms (430 Ohm typical for Pt100, 4020/4300 Ohm for Pt1000).
    r_ref_ohm: f32 = 4020.0,
    /// Nominal RTD resistance at 0 C in Ohms (100.0 for Pt100, 1000.0 for Pt1000).
    r0_ohm: f32 = 1000.0,
    /// Optional temperature offset subtracted from `temp_c` while preserving un-offset `raw_temp_c`.
    temp_offset_c: f32 = 0.0,
    /// Maximum allowed magnitude for `temp_offset_c` clamping (Celsius).
    max_temp_offset_c: f32 = 15.0,
    /// 2-wire, 3-wire, or 4-wire RTD configuration.
    wire_mode: WireMode = .four_wire,
    /// True for 50 Hz mains notch filter; false for 60 Hz notch filter.
    filter_50hz: bool = false,
    /// True for continuous auto-conversion mode; false for on-demand 1-shot mode.
    auto_convert: bool = true,
    /// Valid physical temperature window in Celsius.
    min_valid_temp_c: f32 = -200.0,
    max_valid_temp_c: f32 = 850.0,
    /// Electrical resistance bounds for short/open classification (Ohms).
    short_ohm_thresh: f32 = 800.0,
    open_ohm_thresh: f32 = 2000.0,
    /// Consecutive SPI errors required before latching `.spi_fail`.
    max_spi_errors: u8 = 3,
    /// Optional hardware high fault threshold (15-bit ADC value, default full scale).
    high_fault_threshold: u15 = 0x7FFF,
    /// Optional hardware low fault threshold (15-bit ADC value, default 0).
    low_fault_threshold: u15 = 0x0000,

    /// Standard Pt100 preset (100 Ohm @ 0 C, default 430 Ohm reference resistor).
    pub fn pt100(r_ref_ohm: f32) Config {
        return .{
            .r_ref_ohm = r_ref_ohm,
            .r0_ohm = 100.0,
            .short_ohm_thresh = 15.0,
            .open_ohm_thresh = 400.0,
        };
    }

    /// Standard Pt1000 preset (1000 Ohm @ 0 C, default 4020 Ohm reference resistor).
    pub fn pt1000(r_ref_ohm: f32) Config {
        return .{
            .r_ref_ohm = r_ref_ohm,
            .r0_ohm = 1000.0,
            .short_ohm_thresh = 800.0,
            .open_ohm_thresh = 2000.0,
        };
    }

    pub fn clampedTempOffset(self: Config) f32 {
        if (!std.math.isFinite(self.temp_offset_c) or !std.math.isFinite(self.max_temp_offset_c)) {
            return 0.0;
        }
        const limit = @max(self.max_temp_offset_c, 0.0);
        return std.math.clamp(self.temp_offset_c, -limit, limit);
    }

    pub fn validate(self: Config) Error!void {
        if (!std.math.isFinite(self.r_ref_ohm) or self.r_ref_ohm <= 0.0) return error.InvalidConfig;
        if (!std.math.isFinite(self.r0_ohm) or self.r0_ohm <= 0.0) return error.InvalidConfig;
        if (self.short_ohm_thresh >= self.open_ohm_thresh) return error.InvalidConfig;
        if (self.min_valid_temp_c >= self.max_valid_temp_c) return error.InvalidConfig;
        if (self.max_spi_errors == 0) return error.InvalidConfig;
    }
};

/// Decoded MAX31865 RTD measurement sample.
pub const Sample = struct {
    /// Offset-adjusted temperature (`raw_temp_c - temp_offset_c`).
    temp_c: f32 = 0.0,
    /// Un-offset physical RTD temperature in Celsius (use for safety limits).
    raw_temp_c: f32 = 0.0,
    /// Measured RTD resistance in Ohms.
    resistance_ohm: f32 = 0.0,
    /// Raw 15-bit ADC ratio code (`R_rtd / R_ref * 32768`).
    raw_adc_15: u15 = 0,
    /// Raw MAX31865 fault status register (`0x07`).
    hw_fault_reg: u8 = 0,
    /// Classified fault condition.
    fault: FaultKind = .none,
    /// True on transient SPI errors before `max_spi_errors` latches `.spi_fail`.
    /// Safety controllers MUST withhold heater drive while true.
    spi_transient_err: bool = false,

    pub fn faultFlags(self: Sample) FaultFlags {
        return FaultFlags.fromByte(self.hw_fault_reg);
    }
};

/// Raw register snapshot read from MAX31865.
pub const RawReading = struct {
    rtd_msb: u8,
    rtd_lsb: u8,
    fault_reg: u8,
};

// IEC 60751 Callendar-Van Dusen constants (alpha = 0.00385055 / C).
const cvd_a: f64 = 3.9083e-3;
const cvd_b: f64 = -5.775e-7;
const cvd_c: f64 = -4.183e-12;

/// Build the MAX31865 configuration register byte from `Config`.
pub fn buildConfigByte(cfg: Config, clear_fault: bool, one_shot: bool) u8 {
    var val: u8 = CfgBits.vbias_on;
    if (cfg.auto_convert and !one_shot) val |= CfgBits.conv_auto;
    if (one_shot) val |= CfgBits.one_shot;
    if (cfg.wire_mode.isThreeWire()) val |= CfgBits.three_wire;
    if (clear_fault) val |= CfgBits.fault_clear;
    if (cfg.filter_50hz) val |= CfgBits.filter_50hz;
    return val;
}

/// Build the 2-byte SPI write frame `[0x80, cfg_byte]` for MAX31865 configuration.
pub fn buildConfigFrame(cfg: Config, clear_fault: bool) [2]u8 {
    return .{
        Reg.config_rd | Reg.write_mask,
        buildConfigByte(cfg, clear_fault, false),
    };
}

/// Encode a 15-bit RTD ADC threshold into the MAX31865 `[msb, lsb]` register pair (left-aligned).
pub fn encodeThreshold(adc_15: u15) [2]u8 {
    const word: u16 = @as(u16, adc_15) << 1;
    return .{ @truncate(word >> 8), @truncate(word) };
}

/// Decode a MAX31865 threshold `[msb, lsb]` register pair into a 15-bit ADC value.
pub fn decodeThreshold(msb: u8, lsb: u8) u15 {
    const word: u16 = (@as(u16, msb) << 8) | @as(u16, lsb);
    return @intCast(word >> 1);
}

/// Convert RTD resistance in Ohms to Celsius via IEC 60751 Callendar-Van Dusen.
///
/// - For `R >= R0` (`T >= 0 C`): exact positive quadratic solution.
/// - For `R < R0` (`-200 C <= T < 0 C`): full 4th-order Callendar-Van Dusen solved
///   with bounded Newton-Raphson iterations (zero heap, converges to `< 1e-6 C`).
pub fn rtdOhmToCelsius(r_ohm: f32, r0_ohm: f32) f32 {
    if (!std.math.isFinite(r_ohm) or !std.math.isFinite(r0_ohm) or r0_ohm <= 0.0 or r_ohm <= 0.0) {
        return -273.15;
    }
    const ratio = @as(f64, r_ohm) / @as(f64, r0_ohm);
    if (ratio >= 1.0) {
        const disc = cvd_a * cvd_a - 4.0 * cvd_b * (1.0 - ratio);
        if (disc < 0.0) return -273.15;
        const temp = (-cvd_a + @sqrt(disc)) / (2.0 * cvd_b);
        return @floatCast(temp);
    }

    // Sub-zero: R(T)/R0 = 1 + A*T + B*T^2 + C*(T - 100)*T^3.
    // Seed with linear approximation and refine with 6 Newton-Raphson steps.
    var t: f64 = (ratio - 1.0) / cvd_a;
    var iter: usize = 0;
    while (iter < 6) : (iter += 1) {
        const t2 = t * t;
        const t3 = t2 * t;
        const f = 1.0 + cvd_a * t + cvd_b * t2 + cvd_c * (t - 100.0) * t3 - ratio;
        const df = cvd_a + 2.0 * cvd_b * t + cvd_c * (4.0 * t3 - 300.0 * t2);
        if (@abs(df) < 1e-12) break;
        t -= f / df;
    }
    return @floatCast(t);
}

/// Inverse IEC 60751 Callendar-Van Dusen conversion (Celsius -> Ohms).
pub fn celsiusToRtdOhm(temp_c: f32, r0_ohm: f32) f32 {
    const t = @as(f64, temp_c);
    const t2 = t * t;
    var ratio = 1.0 + cvd_a * t + cvd_b * t2;
    if (t < 0.0) {
        ratio += cvd_c * (t - 100.0) * t2 * t;
    }
    return @floatCast(@as(f64, r0_ohm) * ratio);
}

/// Convert temperature (Celsius) to expected 15-bit MAX31865 ADC code for thresholds/tests.
pub fn celsiusToAdc15(temp_c: f32, cfg: Config) u15 {
    const r_ohm = celsiusToRtdOhm(temp_c, cfg.r0_ohm);
    if (!std.math.isFinite(r_ohm) or r_ohm <= 0.0 or cfg.r_ref_ohm <= 0.0) return 0;
    const scaled = (r_ohm / cfg.r_ref_ohm) * 32768.0;
    const clamped = std.math.clamp(scaled, 0.0, 32767.0);
    return @intFromFloat(@round(clamped));
}

/// Stateful MAX31865 SPI RTD driver and fault-classifying decoder.
pub const Max31865 = struct {
    spi: bus.SpiBus,
    cfg: Config = .{},
    cs_pin: ?bus.GpioPin = null,
    drdy_pin: ?bus.GpioPin = null,
    consecutive_spi_errs: u8 = 0,
    last_good_temp_c: f32 = 25.0,
    last_good_raw_temp_c: f32 = 25.0,
    has_good_sample: bool = false,

    pub fn init(spi: bus.SpiBus, cfg: Config) Error!Max31865 {
        try cfg.validate();
        return .{ .spi = spi, .cfg = cfg };
    }

    pub fn initWithPins(
        spi: bus.SpiBus,
        cs_pin: ?bus.GpioPin,
        drdy_pin: ?bus.GpioPin,
        cfg: Config,
    ) Error!Max31865 {
        try cfg.validate();
        return .{
            .spi = spi,
            .cfg = cfg,
            .cs_pin = cs_pin,
            .drdy_pin = drdy_pin,
        };
    }

    fn spiTransfer(self: *const Max31865, tx: []const u8, rx: []u8) Error!void {
        if (self.cs_pin) |cs| try cs.write(.low);
        const res = self.spi.transfer(tx, rx);
        if (self.cs_pin) |cs| {
            // Always attempt to de-assert CS even if the transfer failed.
            cs.write(.high) catch |cs_err| {
                if (res) |_| return cs_err else |spi_err| return spi_err;
            };
        }
        try res;
    }

    /// Program the MAX31865 configuration register and fault thresholds.
    pub fn configure(self: *Max31865) Error!void {
        try self.cfg.validate();
        try self.setFaultThresholds(self.cfg.low_fault_threshold, self.cfg.high_fault_threshold);
        const frame = buildConfigFrame(self.cfg, true);
        var rx: [2]u8 = undefined;
        try self.spiTransfer(&frame, &rx);
    }

    /// Write the 15-bit low and high hardware fault thresholds (`0x83..0x86`).
    pub fn setFaultThresholds(self: *Max31865, low_adc_15: u15, high_adc_15: u15) Error!void {
        self.cfg.low_fault_threshold = low_adc_15;
        self.cfg.high_fault_threshold = high_adc_15;
        const hi = encodeThreshold(high_adc_15);
        const lo = encodeThreshold(low_adc_15);
        const tx = [5]u8{
            Reg.high_fault_msb_rd | Reg.write_mask,
            hi[0],
            hi[1],
            lo[0],
            lo[1],
        };
        var rx: [5]u8 = undefined;
        try self.spiTransfer(&tx, &rx);
    }

    /// Clear latched hardware fault bits by setting `FAULT_CLEAR` in config register `0x80`.
    pub fn clearFault(self: *Max31865) Error!void {
        const frame = buildConfigFrame(self.cfg, true);
        var rx: [2]u8 = undefined;
        try self.spiTransfer(&frame, &rx);
    }

    /// Trigger a single-shot RTD conversion (`VBIAS | 1-SHOT`).
    pub fn triggerOneShot(self: *Max31865) Error!void {
        const tx = [2]u8{
            Reg.config_rd | Reg.write_mask,
            buildConfigByte(self.cfg, false, true),
        };
        var rx: [2]u8 = undefined;
        try self.spiTransfer(&tx, &rx);
    }

    /// Read the active-low DRDY_N pin if wired; returns `true` when no pin is configured.
    pub fn isDataReady(self: *const Max31865) Error!bool {
        if (self.drdy_pin) |pin| {
            return try pin.isLow();
        }
        return true;
    }

    /// Read the MAX31865 fault status register (`0x07`).
    pub fn readFaultStatus(self: *const Max31865) Error!u8 {
        const tx = [2]u8{ Reg.fault_status_rd, 0x00 };
        var rx: [2]u8 = undefined;
        try self.spiTransfer(&tx, &rx);
        return rx[1];
    }

    /// Burst-read registers `0x01..0x07` (RTD MSB, RTD LSB, thresholds, fault status).
    pub fn readRaw(self: *const Max31865) Error!RawReading {
        const tx = [8]u8{ Reg.rtd_msb_rd, 0, 0, 0, 0, 0, 0, 0 };
        var rx: [8]u8 = undefined;
        try self.spiTransfer(&tx, &rx);
        return .{
            .rtd_msb = rx[1],
            .rtd_lsb = rx[2],
            .fault_reg = rx[7],
        };
    }

    /// Perform an SPI burst read and decode into a classified `Sample`.
    /// Transport errors are routed through `recordSpiError()` so transient SPI
    /// glitches flag `spi_transient_err` before latching `.spi_fail`.
    pub fn readSample(self: *Max31865) Sample {
        const raw = self.readRaw() catch return self.recordSpiError();
        return self.decode(raw.rtd_msb, raw.rtd_lsb, raw.fault_reg);
    }

    /// Record an SPI transport failure. Flags `spi_transient_err = true` on ticks
    /// prior to `max_spi_errors`, then latches `fault = .spi_fail`.
    pub fn recordSpiError(self: *Max31865) Sample {
        if (self.consecutive_spi_errs < 255) self.consecutive_spi_errs += 1;
        const latched = self.consecutive_spi_errs >= self.cfg.max_spi_errors;
        return .{
            .temp_c = self.last_good_temp_c,
            .raw_temp_c = self.last_good_raw_temp_c,
            .fault = if (latched) .spi_fail else .none,
            .spi_transient_err = !latched,
        };
    }

    /// Decode raw RTD MSB, RTD LSB, and Fault Status bytes into a classified `Sample`.
    pub fn decode(self: *Max31865, rtd_msb: u8, rtd_lsb: u8, fault_reg: u8) Sample {
        // All-0xFF across RTD and fault bytes indicates a floating or dead SPI bus.
        if (rtd_msb == 0xFF and rtd_lsb == 0xFF and fault_reg == 0xFF) {
            return self.recordSpiError();
        }
        if (rtd_msb == 0x00 and rtd_lsb == 0x00 and fault_reg == 0x00) {
            return .{
                .temp_c = 0.0,
                .raw_temp_c = 0.0,
                .resistance_ohm = 0.0,
                .raw_adc_15 = 0,
                .hw_fault_reg = 0,
                .fault = .short,
            };
        }

        self.consecutive_spi_errs = 0;

        const raw_word: u16 = (@as(u16, rtd_msb) << 8) | @as(u16, rtd_lsb);
        const lsb_fault = (raw_word & 0x0001) != 0;
        const adc_15: u15 = @intCast(raw_word >> 1);
        const r_ohm: f32 = (@as(f32, @floatFromInt(adc_15)) * self.cfg.r_ref_ohm) / 32768.0;
        const raw_temp_c = rtdOhmToCelsius(r_ohm, self.cfg.r0_ohm);
        const adjusted_temp_c = raw_temp_c - self.cfg.clampedTempOffset();

        var out = Sample{
            .temp_c = adjusted_temp_c,
            .raw_temp_c = raw_temp_c,
            .resistance_ohm = r_ohm,
            .raw_adc_15 = adc_15,
            .hw_fault_reg = fault_reg,
            .fault = .none,
            .spi_transient_err = false,
        };

        // 1. Electrical open circuit (ADC railed high, R >= open threshold, or REFIN fault).
        if (adc_15 >= 0x7FF0 or
            r_ohm >= self.cfg.open_ohm_thresh or
            (fault_reg & (FaultBits.refin_high | FaultBits.refin_low)) != 0)
        {
            out.fault = .open;
            return out;
        }

        // 2. Electrical short circuit (ADC near zero, R <= short threshold, or RTDIN- low).
        if (adc_15 <= 0x0010 or
            r_ohm <= self.cfg.short_ohm_thresh or
            (fault_reg & FaultBits.rtdin_low) != 0)
        {
            out.fault = .short;
            return out;
        }

        // 3. Out-of-range temperature or hardware threshold / over-under-voltage flag.
        if (lsb_fault or
            (fault_reg & (FaultBits.rtd_high_thresh | FaultBits.rtd_low_thresh | FaultBits.over_under_volt)) != 0 or
            !std.math.isFinite(raw_temp_c) or
            raw_temp_c < self.cfg.min_valid_temp_c or
            raw_temp_c > self.cfg.max_valid_temp_c)
        {
            out.fault = .out_of_range;
            return out;
        }

        self.last_good_raw_temp_c = raw_temp_c;
        self.last_good_temp_c = adjusted_temp_c;
        self.has_good_sample = true;
        return out;
    }
};

// ============================================================================
// Host Unit Tests (Mock SPI + Callendar-Van Dusen + Fault Classification)
// ============================================================================

const MockMax31865 = struct {
    regs: [8]u8 = .{ 0, 0, 0, 0xFF, 0xFE, 0x00, 0x00, 0x00 },
    inject_err: ?bus.BusError = null,
    transfers: u32 = 0,
    fault_clears: u32 = 0,
    cs_high: bool = true,
    cs_transitions: u32 = 0,
    drdy_low: bool = true,

    fn spiTransfer(ctx: *anyopaque, tx: []const u8, rx: []u8) bus.BusError!void {
        const self: *@This() = @ptrCast(@alignCast(ctx));
        self.transfers += 1;
        if (self.inject_err) |e| return e;
        const addr = tx[0] & 0x7F;
        const is_write = (tx[0] & Reg.write_mask) != 0;
        rx[0] = 0x00;
        if (is_write) {
            var i: usize = 1;
            while (i < tx.len) : (i += 1) {
                const idx = addr + (i - 1);
                if (idx < self.regs.len) {
                    if (idx == Reg.config_rd and (tx[i] & CfgBits.fault_clear) != 0) {
                        self.regs[Reg.fault_status_rd] = 0;
                        self.fault_clears += 1;
                        self.regs[idx] = tx[i] & ~CfgBits.fault_clear;
                    } else {
                        self.regs[idx] = tx[i];
                    }
                }
                rx[i] = 0x00;
            }
        } else {
            var i: usize = 1;
            while (i < tx.len) : (i += 1) {
                const idx = addr + (i - 1);
                rx[i] = if (idx < self.regs.len) self.regs[idx] else 0xFF;
            }
        }
    }

    fn csWrite(ctx: *anyopaque, level: bus.GpioLevel) bus.GpioError!void {
        const self: *@This() = @ptrCast(@alignCast(ctx));
        const high = (level == .high);
        if (self.cs_high != high) {
            self.cs_high = high;
            self.cs_transitions += 1;
        }
    }

    fn csRead(ctx: *anyopaque) bus.GpioError!bus.GpioLevel {
        const self: *@This() = @ptrCast(@alignCast(ctx));
        return if (self.cs_high) .high else .low;
    }

    fn drdyRead(ctx: *anyopaque) bus.GpioError!bus.GpioLevel {
        const self: *@This() = @ptrCast(@alignCast(ctx));
        return if (self.drdy_low) .low else .high;
    }

    fn drdyWrite(_: *anyopaque, _: bus.GpioLevel) bus.GpioError!void {
        return error.UnsupportedMode;
    }

    fn setRtdAdc(self: *MockMax31865, adc_15: u15, lsb_fault: bool, fault_reg: u8) void {
        const word: u16 = (@as(u16, adc_15) << 1) | @as(u16, if (lsb_fault) 1 else 0);
        self.regs[Reg.rtd_msb_rd] = @truncate(word >> 8);
        self.regs[Reg.rtd_lsb_rd] = @truncate(word);
        self.regs[Reg.fault_status_rd] = fault_reg;
    }

    fn spi(self: *MockMax31865) bus.SpiBus {
        return .{ .ctx = @ptrCast(self), .vtable = &.{ .transfer = spiTransfer } };
    }

    fn csPin(self: *MockMax31865) bus.GpioPin {
        return .{ .ctx = @ptrCast(self), .vtable = &.{ .read = csRead, .write = csWrite } };
    }

    fn drdyPin(self: *MockMax31865) bus.GpioPin {
        return .{ .ctx = @ptrCast(self), .vtable = &.{ .read = drdyRead, .write = drdyWrite } };
    }
};

test "IEC 60751 Callendar-Van Dusen matches Pt100 and Pt1000 positive and negative reference points" {
    // Pt1000 positive temperatures
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), rtdOhmToCelsius(1000.0, 1000.0), 0.005);
    try std.testing.expectApproxEqAbs(@as(f32, 100.0), rtdOhmToCelsius(1385.055, 1000.0), 0.01);
    const r93 = celsiusToRtdOhm(93.0, 1000.0);
    try std.testing.expectApproxEqAbs(@as(f32, 93.0), rtdOhmToCelsius(r93, 1000.0), 0.01);

    // Pt100 positive and negative temperatures (IEC 60751 table values)
    try std.testing.expectApproxEqAbs(@as(f32, 0.0), rtdOhmToCelsius(100.0, 100.0), 0.005);
    try std.testing.expectApproxEqAbs(@as(f32, 100.0), rtdOhmToCelsius(138.5055, 100.0), 0.01);
    // -100 C -> 60.256 Ohm; -200 C -> 18.520 Ohm
    try std.testing.expectApproxEqAbs(@as(f32, -100.0), rtdOhmToCelsius(60.256, 100.0), 0.02);
    try std.testing.expectApproxEqAbs(@as(f32, -200.0), rtdOhmToCelsius(18.520, 100.0), 0.05);
    // Round-trip at -50 C on Pt1000
    const r_neg50 = celsiusToRtdOhm(-50.0, 1000.0);
    try std.testing.expectApproxEqAbs(@as(f32, -50.0), rtdOhmToCelsius(r_neg50, 1000.0), 0.01);
}

test "MAX31865 configures 2/3/4-wire, thresholds, reads Pt1000 over SPI, and handles CS/DRDY" {
    var mock = MockMax31865{};
    var cfg = Config.pt1000(4020.0);
    cfg.wire_mode = .three_wire;
    cfg.filter_50hz = true;
    cfg.temp_offset_c = 6.0;
    cfg.min_valid_temp_c = 0.0;
    cfg.max_valid_temp_c = 175.0;
    cfg.high_fault_threshold = celsiusToAdc15(175.0, cfg);
    cfg.low_fault_threshold = celsiusToAdc15(0.0, cfg);

    var drv = try Max31865.initWithPins(mock.spi(), mock.csPin(), mock.drdyPin(), cfg);
    try drv.configure();

    try std.testing.expect(mock.cs_high);
    try std.testing.expectEqual(@as(u32, 4), mock.cs_transitions); // 2 transactions x (low+high)
    try std.testing.expectEqual(
        CfgBits.vbias_on | CfgBits.conv_auto | CfgBits.three_wire | CfgBits.filter_50hz,
        mock.regs[Reg.config_rd],
    );
    try std.testing.expectEqual(cfg.high_fault_threshold, decodeThreshold(mock.regs[Reg.high_fault_msb_rd], mock.regs[Reg.high_fault_lsb_rd]));
    try std.testing.expectEqual(cfg.low_fault_threshold, decodeThreshold(mock.regs[Reg.low_fault_msb_rd], mock.regs[Reg.low_fault_lsb_rd]));
    try std.testing.expect(try drv.isDataReady());

    // Simulate 93.0 C boiler reading.
    mock.setRtdAdc(celsiusToAdc15(93.0, cfg), false, 0x00);
    const s = drv.readSample();
    try std.testing.expectEqual(FaultKind.none, s.fault);
    try std.testing.expect(!s.spi_transient_err);
    try std.testing.expectApproxEqAbs(@as(f32, 93.0), s.raw_temp_c, 0.15);
    try std.testing.expectApproxEqAbs(@as(f32, 87.0), s.temp_c, 0.15);
}

test "MAX31865 classifies open, short, over-temp OOR, and transient vs latched SPI faults" {
    var mock = MockMax31865{};
    var cfg = Config.pt1000(4020.0);
    cfg.min_valid_temp_c = 0.0;
    cfg.max_valid_temp_c = 175.0;
    var drv = try Max31865.init(mock.spi(), cfg);

    // Open circuit (railed high)
    mock.setRtdAdc(0x7FFF, true, FaultBits.rtd_high_thresh);
    try std.testing.expectEqual(FaultKind.open, drv.readSample().fault);

    // Shorted RTD (all zero)
    mock.regs[Reg.rtd_msb_rd] = 0;
    mock.regs[Reg.rtd_lsb_rd] = 0;
    mock.regs[Reg.fault_status_rd] = 0;
    try std.testing.expectEqual(FaultKind.short, drv.readSample().fault);

    // Out-of-range over-temp (185 C < open_ohm_thresh) with rtd_high_thresh must be .out_of_range, not .open
    mock.setRtdAdc(celsiusToAdc15(185.0, cfg), true, FaultBits.rtd_high_thresh);
    const oor = drv.readSample();
    try std.testing.expectEqual(FaultKind.out_of_range, oor.fault);
    try std.testing.expect(oor.faultFlags().rtd_high_thresh);
    try drv.clearFault();
    try std.testing.expectEqual(@as(u8, 0), try drv.readFaultStatus());

    // 3 consecutive SPI transport errors: ticks 1-2 flag spi_transient_err, tick 3 latches .spi_fail
    mock.inject_err = error.Timeout;
    const e1 = drv.readSample();
    try std.testing.expectEqual(FaultKind.none, e1.fault);
    try std.testing.expect(e1.spi_transient_err);
    const e2 = drv.readSample();
    try std.testing.expectEqual(FaultKind.none, e2.fault);
    try std.testing.expect(e2.spi_transient_err);
    const e3 = drv.readSample();
    try std.testing.expectEqual(FaultKind.spi_fail, e3.fault);
    try std.testing.expect(!e3.spi_transient_err);
}

test "MAX31865 Pt100 preset and invalid config rejection" {
    var mock = MockMax31865{};
    var bad = Config.pt100(0.0);
    try std.testing.expectError(error.InvalidConfig, Max31865.init(mock.spi(), bad));
    bad = Config.pt100(430.0);
    bad.max_spi_errors = 0;
    try std.testing.expectError(error.InvalidConfig, Max31865.init(mock.spi(), bad));

    const pt100_cfg = Config.pt100(430.0);
    var drv = try Max31865.init(mock.spi(), pt100_cfg);
    mock.setRtdAdc(celsiusToAdc15(25.0, pt100_cfg), false, 0x00);
    const s = drv.readSample();
    try std.testing.expectEqual(FaultKind.none, s.fault);
    try std.testing.expectApproxEqAbs(@as(f32, 25.0), s.raw_temp_c, 0.2);
}

test "MAX31865 one-shot mode sets 1-shot bit and CS always de-asserts after SPI error" {
    var mock = MockMax31865{};
    var cfg = Config.pt1000(4020.0);
    cfg.auto_convert = false;
    var drv = try Max31865.initWithPins(mock.spi(), mock.csPin(), null, cfg);

    try drv.triggerOneShot();
    try std.testing.expectEqual(CfgBits.vbias_on | CfgBits.one_shot, mock.regs[Reg.config_rd]);
    try std.testing.expect(mock.cs_high);

    mock.inject_err = error.IoError;
    try std.testing.expectError(error.IoError, drv.readRaw());
    try std.testing.expect(mock.cs_high);
}
