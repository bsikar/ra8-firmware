//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Sony IMX708 (Raspberry Pi Camera Module 3 / SC1223) 2-lane MIPI CSI-2
//! image sensor driver for `ereader_rev1` (RA8P1 VIN0 + dedicated IIC1_CAM).
//!
//! Hardware contract (`ereader_rev1_spec.md` §4.9):
//! - 7-bit I2C / CCI address: `0x1A` (8-bit write `0x34`), 16-bit BE reg addrs.
//! - Onboard 24.000 MHz XVCLK oscillator (host MCLK not required).
//! - 2-lane MIPI CSI-2 @ ~450 MHz link frequency (`CSI_LANE_MODE = 0x01`).
//! - Power/reset: `CAM_PWR_EN` gates `CAM_3V3` + `+1V8_MIPI_HOST` + `U328`
//!   PCA9306 isolator; `PWUP` low >= 100 ms, then high >= 50 ms before SCCB.

const std = @import("std");
const bus_mod = @import("bus.zig");

pub const I2cBus = bus_mod.I2cBus;
pub const GpioPin = bus_mod.GpioPin;
pub const Clock = bus_mod.Clock;
pub const BusError = bus_mod.BusError;
pub const GpioError = bus_mod.GpioError;

/// Default 7-bit CCI address of Sony IMX708.
pub const i2c_addr: u7 = 0x1A;
/// Expected 16-bit chip ID read from `0x0016..0x0017`.
pub const chip_id_expected: u16 = 0x0708;
/// Native full-resolution sensor array dimensions (12 MP, 16:9).
pub const full_width: u16 = 4608;
pub const full_height: u16 = 2592;
/// Onboard oscillator frequency on RPi Camera Module 3 (SC1223).
pub const onboard_xvclk_hz: u32 = 24_000_000;
/// Nominal 2-lane MIPI CSI-2 link clock frequency (Hz).
pub const default_mipi_link_hz: u32 = 450_000_000;
/// Mandatory reset/power-up sequencing minimums (ms).
pub const pwup_low_reset_min_ms: u32 = 100;
pub const pwup_high_before_sccb_min_ms: u32 = 50;
pub const sw_reset_settle_ms: u32 = 10;

/// Sony IMX708 16-bit CCI register addresses.
pub const Reg = struct {
    pub const chip_id: u16 = 0x0016;
    pub const mode_select: u16 = 0x0100;
    pub const img_orientation: u16 = 0x0101;
    pub const sw_reset: u16 = 0x0103;
    pub const grouped_param_hold: u16 = 0x0104;
    pub const csi_lane_mode: u16 = 0x0114;
    pub const exclk_freq: u16 = 0x0136;
    pub const coarse_integration_time: u16 = 0x0202;
    pub const ana_gain_global: u16 = 0x0204;
    pub const dig_gain_gr: u16 = 0x020E;
    pub const dig_gain_r: u16 = 0x0210;
    pub const dig_gain_b: u16 = 0x0212;
    pub const dig_gain_gb: u16 = 0x0214;
    pub const hdr_mode: u16 = 0x0220;
    pub const frm_length_lines: u16 = 0x0340;
    pub const line_length_pck: u16 = 0x0342;
    pub const x_addr_start: u16 = 0x0344;
    pub const y_addr_start: u16 = 0x0346;
    pub const x_addr_end: u16 = 0x0348;
    pub const y_addr_end: u16 = 0x034A;
    pub const x_output_size: u16 = 0x034C;
    pub const y_output_size: u16 = 0x034E;
    pub const binning_mode: u16 = 0x0900;
    pub const binning_type: u16 = 0x0901;
    pub const pdaf_ctrl: u16 = 0x3091;
    pub const pdaf_out_ctrl: u16 = 0x30A2;
};

/// Analogue gain register bounds (`gain = 1024 / (1024 - reg)`).
pub const ana_gain_min_reg: u16 = 112;
pub const ana_gain_max_reg: u16 = 960;
/// Digital gain U8.8 fixed-point bounds (`0x0100` = 1.0x, `0x0FFF` ~= 16.0x).
pub const dig_gain_min_q8: u16 = 0x0100;
pub const dig_gain_max_q8: u16 = 0x0FFF;
/// Exposure margin: `coarse_integration_time <= frm_length_lines - 48`.
pub const exposure_vts_margin: u16 = 48;

pub const Error = BusError || GpioError || error{
    UnexpectedChipId,
    InvalidCrop,
    InvalidMode,
    InvalidPdafPacket,
    NotPowered,
};

/// Sensor readout / binning operating modes for 2-lane MIPI CSI-2.
pub const Mode = enum(u8) {
    full_4608x2592,
    binned_2304x1296,
    binned_1536x864,
    hdr_2304x1296,

    pub const Geometry = struct {
        width: u16,
        height: u16,
        hts_pck: u16,
        vts_lines: u16,
        line_time_ns: u32,
        binning_mode: u8,
        binning_type: u8,
        hdr_enable: bool,
        pdaf_enable: bool,
    };

    pub fn geometry(self: Mode) Geometry {
        return switch (self) {
            .full_4608x2592 => .{
                .width = 4608,
                .height = 2592,
                .hts_pck = 15648,
                .vts_lines = 2649,
                .line_time_ns = 26_190,
                .binning_mode = 0x00,
                .binning_type = 0x11,
                .hdr_enable = false,
                .pdaf_enable = true,
            },
            .binned_2304x1296 => .{
                .width = 2304,
                .height = 1296,
                .hts_pck = 7824,
                .vts_lines = 1325,
                .line_time_ns = 13_095,
                .binning_mode = 0x01,
                .binning_type = 0x22,
                .hdr_enable = false,
                .pdaf_enable = true,
            },
            .binned_1536x864 => .{
                .width = 1536,
                .height = 864,
                .hts_pck = 5600,
                .vts_lines = 960,
                .line_time_ns = 9_375,
                .binning_mode = 0x01,
                .binning_type = 0x22,
                .hdr_enable = false,
                .pdaf_enable = true,
            },
            .hdr_2304x1296 => .{
                .width = 2304,
                .height = 1296,
                .hts_pck = 7824,
                .vts_lines = 1325,
                .line_time_ns = 13_095,
                .binning_mode = 0x01,
                .binning_type = 0x22,
                .hdr_enable = true,
                .pdaf_enable = false,
            },
        };
    }
};

/// Sensor ROI crop rectangle in native sensor pixel coordinates.
pub const CropRect = struct {
    x: u16,
    y: u16,
    width: u16,
    height: u16,
};

/// Mirror / flip orientation.
pub const Orientation = struct {
    hflip: bool = false,
    vflip: bool = false,

    pub fn toReg(self: Orientation) u8 {
        return (@as(u8, @intFromBool(self.hflip))) | (@as(u8, @intFromBool(self.vflip)) << 1);
    }
};

/// Atomic auto-exposure update applied inside `GROUPED_PARAMETER_HOLD`.
pub const AeUpdate = struct {
    exposure_lines: u16,
    ana_gain_milli: u32,
    dig_gain_q8: u16 = dig_gain_min_q8,
};

/// Decoded PDAF focus telemetry summary from an IMX708 embedded PDAF packet.
pub const PdafSummary = struct {
    phase_q4: i16,
    confidence: u16,
    valid_zones: u16,
};

/// Hardware wiring passed into `Imx708.init`.
pub const Config = struct {
    i2c: I2cBus,
    clock: Clock,
    pwr_en: ?GpioPin = null,
    pwup: ?GpioPin = null,
    addr: u7 = i2c_addr,
};

/// Stateful Sony IMX708 driver handle (zero heap allocations).
pub const Imx708 = struct {
    cfg: Config,
    powered: bool = false,
    streaming: bool = false,
    mode: Mode = .binned_2304x1296,
    vts_lines: u16 = Mode.binned_2304x1296.geometry().vts_lines,
    exposure_lines: u16 = 500,
    ana_gain_reg: u16 = ana_gain_min_reg,
    dig_gain_q8: u16 = dig_gain_min_q8,

    pub fn init(cfg: Config) Imx708 {
        return .{ .cfg = cfg };
    }

    /// Execute `ereader_rev1` power/reset sequence (>=100 ms low, >=50 ms high).
    pub fn powerOn(self: *Imx708) Error!void {
        if (self.cfg.pwup) |pin| try pin.write(.low);
        if (self.cfg.pwr_en) |pin| try pin.write(.high);
        self.cfg.clock.delayMs(pwup_low_reset_min_ms);
        if (self.cfg.pwup) |pin| try pin.write(.high);
        self.cfg.clock.delayMs(pwup_high_before_sccb_min_ms);
        self.powered = true;
        self.streaming = false;
    }

    /// Stop streaming cleanly and de-assert `PWUP` and `CAM_PWR_EN`.
    pub fn powerOff(self: *Imx708) Error!void {
        if (self.powered and self.streaming) {
            self.stopStreaming() catch {};
        }
        if (self.cfg.pwup) |pin| try pin.write(.low);
        if (self.cfg.pwr_en) |pin| try pin.write(.low);
        self.powered = false;
        self.streaming = false;
    }

    /// Read and verify the IMX708 chip ID (`0x0708`).
    pub fn verifyChipId(self: *const Imx708) Error!u16 {
        if (!self.powered) return error.NotPowered;
        const id = try self.cfg.i2c.readReg16Addr16Be(self.cfg.addr, Reg.chip_id);
        if (id != chip_id_expected) return error.UnexpectedChipId;
        return id;
    }

    /// Issue CCI software reset (`SW_RESET = 1`) and wait for settle.
    pub fn softReset(self: *Imx708) Error!void {
        if (!self.powered) return error.NotPowered;
        try self.cfg.i2c.writeReg16Addr8(self.cfg.addr, Reg.sw_reset, 0x01);
        self.cfg.clock.delayMs(sw_reset_settle_ms);
        self.streaming = false;
    }

    /// Configure 2-lane MIPI CSI-2, 24 MHz EXCLK, geometry, binning, HDR, and PDAF.
    pub fn configureMode(self: *Imx708, mode: Mode) Error!void {
        if (!self.powered) return error.NotPowered;
        if (self.streaming) try self.stopStreaming();

        const g = mode.geometry();
        const i2c = self.cfg.i2c;
        const addr = self.cfg.addr;

        try i2c.writeReg16Addr8(addr, Reg.csi_lane_mode, 0x01);
        try i2c.writeReg16Addr16Be(addr, Reg.exclk_freq, 0x1800);
        try i2c.writeReg16Addr16Be(addr, Reg.x_addr_start, 0);
        try i2c.writeReg16Addr16Be(addr, Reg.y_addr_start, 0);
        try i2c.writeReg16Addr16Be(addr, Reg.x_addr_end, full_width - 1);
        try i2c.writeReg16Addr16Be(addr, Reg.y_addr_end, full_height - 1);
        try i2c.writeReg16Addr16Be(addr, Reg.x_output_size, g.width);
        try i2c.writeReg16Addr16Be(addr, Reg.y_output_size, g.height);
        try i2c.writeReg16Addr16Be(addr, Reg.line_length_pck, g.hts_pck);
        try i2c.writeReg16Addr16Be(addr, Reg.frm_length_lines, g.vts_lines);
        try i2c.writeReg16Addr8(addr, Reg.binning_mode, g.binning_mode);
        try i2c.writeReg16Addr8(addr, Reg.binning_type, g.binning_type);
        try i2c.writeReg16Addr8(addr, Reg.hdr_mode, if (g.hdr_enable) 0x01 else 0x00);
        try i2c.writeReg16Addr8(addr, Reg.pdaf_ctrl, if (g.pdaf_enable) 0x01 else 0x00);
        try i2c.writeReg16Addr8(addr, Reg.pdaf_out_ctrl, if (g.pdaf_enable) 0x01 else 0x00);

        self.mode = mode;
        self.vts_lines = g.vts_lines;
        const clamped_exp = clampExposure(self.exposure_lines, g.vts_lines);
        try i2c.writeReg16Addr16Be(addr, Reg.coarse_integration_time, clamped_exp);
        self.exposure_lines = clamped_exp;
    }

    /// Set a sensor ROI crop window (even coordinates, strictly inside 4608x2592).
    pub fn setCrop(self: *Imx708, crop: CropRect) Error!void {
        if (!self.powered) return error.NotPowered;
        if (crop.width == 0 or crop.height == 0) return error.InvalidCrop;
        if ((crop.x & 1) != 0 or (crop.y & 1) != 0 or (crop.width & 1) != 0 or (crop.height & 1) != 0) {
            return error.InvalidCrop;
        }
        const x_end: u32 = @as(u32, crop.x) + @as(u32, crop.width);
        const y_end: u32 = @as(u32, crop.y) + @as(u32, crop.height);
        if (x_end > full_width or y_end > full_height) return error.InvalidCrop;

        const i2c = self.cfg.i2c;
        const addr = self.cfg.addr;
        try i2c.writeReg16Addr8(addr, Reg.grouped_param_hold, 0x01);
        errdefer i2c.writeReg16Addr8(addr, Reg.grouped_param_hold, 0x00) catch {};
        try i2c.writeReg16Addr16Be(addr, Reg.x_addr_start, crop.x);
        try i2c.writeReg16Addr16Be(addr, Reg.y_addr_start, crop.y);
        try i2c.writeReg16Addr16Be(addr, Reg.x_addr_end, @intCast(x_end - 1));
        try i2c.writeReg16Addr16Be(addr, Reg.y_addr_end, @intCast(y_end - 1));
        try i2c.writeReg16Addr8(addr, Reg.grouped_param_hold, 0x00);
    }

    /// Configure horizontal / vertical flip bits.
    pub fn setOrientation(self: *Imx708, orient: Orientation) Error!void {
        if (!self.powered) return error.NotPowered;
        try self.cfg.i2c.writeReg16Addr8(self.cfg.addr, Reg.img_orientation, orient.toReg());
    }

    /// Enter MIPI CSI-2 streaming mode (`MODE_SELECT = 0x01`).
    pub fn startStreaming(self: *Imx708) Error!void {
        if (!self.powered) return error.NotPowered;
        try self.cfg.i2c.writeReg16Addr8(self.cfg.addr, Reg.mode_select, 0x01);
        self.streaming = true;
    }

    /// Return to software standby (`MODE_SELECT = 0x00`).
    pub fn stopStreaming(self: *Imx708) Error!void {
        if (!self.powered) return error.NotPowered;
        try self.cfg.i2c.writeReg16Addr8(self.cfg.addr, Reg.mode_select, 0x00);
        self.streaming = false;
    }

    /// Set exposure in coarse integration lines (automatically extends VTS if needed).
    pub fn setExposureLines(self: *Imx708, lines: u16) Error!u16 {
        if (!self.powered) return error.NotPowered;
        const min_vts = self.mode.geometry().vts_lines;
        const clamped = @max(@as(u16, 1), lines);
        const required_vts = @max(min_vts, clamped +| exposure_vts_margin);
        const eff_lines = clampExposure(clamped, required_vts);
        if (required_vts != self.vts_lines) {
            try self.cfg.i2c.writeReg16Addr16Be(self.cfg.addr, Reg.frm_length_lines, required_vts);
            self.vts_lines = required_vts;
        }
        try self.cfg.i2c.writeReg16Addr16Be(self.cfg.addr, Reg.coarse_integration_time, eff_lines);
        self.exposure_lines = eff_lines;
        return eff_lines;
    }

    /// Convert exposure duration in microseconds into coarse lines and apply it.
    pub fn setExposureUs(self: *Imx708, exposure_us: u32) Error!u16 {
        const line_ns: u64 = self.mode.geometry().line_time_ns;
        const raw_lines: u64 = (@as(u64, exposure_us) * 1000) / line_ns;
        const lines: u16 = @intCast(@min(@max(raw_lines, 1), 65000));
        return self.setExposureLines(lines);
    }

    /// Convert linear milli-gain (`1123`..`16000`) to `ANA_GAIN_GLOBAL` register code.
    pub fn analogueGainRegFromMilli(gain_milli: u32) u16 {
        const g: u32 = @max(@as(u32, 1123), @min(gain_milli, 16_000));
        const denom = (1024 * 1000) / g;
        const raw = if (denom >= 1024) 0 else (1024 - denom);
        return @intCast(@max(ana_gain_min_reg, @min(raw, ana_gain_max_reg)));
    }

    /// Set global analogue gain from linear milli-gain (`1123..16000`).
    pub fn setAnalogueGainMilli(self: *Imx708, gain_milli: u32) Error!u16 {
        if (!self.powered) return error.NotPowered;
        const code = analogueGainRegFromMilli(gain_milli);
        try self.cfg.i2c.writeReg16Addr16Be(self.cfg.addr, Reg.ana_gain_global, code);
        self.ana_gain_reg = code;
        return code;
    }

    /// Set uniform 4-channel digital gain in U8.8 fixed point (`0x0100..0x0FFF`).
    pub fn setDigitalGainQ8(self: *Imx708, gain_q8: u16) Error!u16 {
        if (!self.powered) return error.NotPowered;
        const clamped = @max(dig_gain_min_q8, @min(gain_q8, dig_gain_max_q8));
        const regs = [_]u16{ Reg.dig_gain_gr, Reg.dig_gain_r, Reg.dig_gain_b, Reg.dig_gain_gb };
        for (regs) |r| {
            try self.cfg.i2c.writeReg16Addr16Be(self.cfg.addr, r, clamped);
        }
        self.dig_gain_q8 = clamped;
        return clamped;
    }

    /// Atomically apply exposure + gains inside `GROUPED_PARAMETER_HOLD`.
    pub fn applyAeUpdate(self: *Imx708, update: AeUpdate) Error!void {
        if (!self.powered) return error.NotPowered;
        const i2c = self.cfg.i2c;
        const addr = self.cfg.addr;
        try i2c.writeReg16Addr8(addr, Reg.grouped_param_hold, 0x01);
        errdefer i2c.writeReg16Addr8(addr, Reg.grouped_param_hold, 0x00) catch {};
        _ = try self.setExposureLines(update.exposure_lines);
        _ = try self.setAnalogueGainMilli(update.ana_gain_milli);
        _ = try self.setDigitalGainQ8(update.dig_gain_q8);
        try i2c.writeReg16Addr8(addr, Reg.grouped_param_hold, 0x00);
    }
};

fn clampExposure(lines: u16, vts: u16) u16 {
    const max_lines = if (vts > exposure_vts_margin) vts - exposure_vts_margin else 1;
    return @max(@as(u16, 1), @min(lines, max_lines));
}

/// Parse packed IMX708 PDAF zone records (`4` bytes/zone: u16 BE confidence + i16 BE Q4 phase).
pub fn parsePdafPacket(packet: []const u8, min_confidence: u16) Error!PdafSummary {
    if (packet.len == 0 or (packet.len % 4) != 0) return error.InvalidPdafPacket;
    var weighted_sum: i64 = 0;
    var weight_total: u64 = 0;
    var conf_sum: u64 = 0;
    var valid: u16 = 0;

    var off: usize = 0;
    while (off < packet.len) : (off += 4) {
        const conf = std.mem.readInt(u16, packet[off..][0..2], .big) & 0x03FF;
        const phase = std.mem.readInt(i16, packet[off + 2 ..][0..2], .big);
        if (conf >= min_confidence) {
            weighted_sum += @as(i64, phase) * @as(i64, conf);
            weight_total += conf;
            conf_sum += conf;
            valid += 1;
        }
    }
    if (valid == 0 or weight_total == 0) {
        return .{ .phase_q4 = 0, .confidence = 0, .valid_zones = 0 };
    }
    const avg_phase = @divTrunc(weighted_sum, @as(i64, @intCast(weight_total)));
    return .{
        .phase_q4 = @intCast(std.math.clamp(avg_phase, std.math.minInt(i16), std.math.maxInt(i16))),
        .confidence = @intCast(@min(conf_sum / valid, 1023)),
        .valid_zones = valid,
    };
}

test "Imx708 powerOn enforces reset timings and verifies chip ID 0x0708" {
    var mock_i2c: bus_mod.MockI2cBus = .{};
    var pwr_en: bus_mod.MockGpioPin = .{};
    var pwup: bus_mod.MockGpioPin = .{};
    var clk: bus_mod.MockClock = .{};

    mock_i2c.setReg(i2c_addr, Reg.chip_id, 0x07);
    mock_i2c.setReg(i2c_addr, Reg.chip_id + 1, 0x08);

    var cam = Imx708.init(.{
        .i2c = mock_i2c.bus(),
        .clock = clk.clock(),
        .pwr_en = pwr_en.pin(),
        .pwup = pwup.pin(),
    });

    try std.testing.expectError(error.NotPowered, cam.verifyChipId());
    try cam.powerOn();
    try std.testing.expectEqual(bus_mod.GpioLevel.high, pwr_en.level);
    try std.testing.expectEqual(bus_mod.GpioLevel.high, pwup.level);
    try std.testing.expectEqual(@as(u64, 150), clk.total_delayed_ms);
    try std.testing.expectEqual(@as(u16, 0x0708), try cam.verifyChipId());

    mock_i2c.setReg(i2c_addr, Reg.chip_id + 1, 0x99);
    try std.testing.expectError(error.UnexpectedChipId, cam.verifyChipId());
}

test "Imx708 configureMode, crop validation, AE atomic hold, and streaming lifecycle" {
    var mock_i2c: bus_mod.MockI2cBus = .{};
    var clk: bus_mod.MockClock = .{};
    var cam = Imx708.init(.{ .i2c = mock_i2c.bus(), .clock = clk.clock() });
    try cam.powerOn();

    try cam.configureMode(.binned_2304x1296);
    try std.testing.expectEqual(@as(u8, 0x01), mock_i2c.getReg(i2c_addr, Reg.csi_lane_mode).?);
    try std.testing.expectEqual(@as(u8, 0x18), mock_i2c.getReg(i2c_addr, Reg.exclk_freq).?);
    try std.testing.expectEqual(@as(u8, 0x01), mock_i2c.getReg(i2c_addr, Reg.pdaf_ctrl).?);

    try std.testing.expectError(error.InvalidCrop, cam.setCrop(.{ .x = 1, .y = 0, .width = 100, .height = 100 }));
    try std.testing.expectError(error.InvalidCrop, cam.setCrop(.{ .x = 4000, .y = 0, .width = 1000, .height = 100 }));
    try cam.setCrop(.{ .x = 128, .y = 64, .width = 1920, .height = 1080 });
    try std.testing.expectEqual(@as(u8, 0x00), mock_i2c.getReg(i2c_addr, Reg.grouped_param_hold).?);

    try cam.applyAeUpdate(.{ .exposure_lines = 2000, .ana_gain_milli = 4000, .dig_gain_q8 = 0x0200 });
    try std.testing.expectEqual(@as(u16, 2048), cam.vts_lines);
    try std.testing.expectEqual(@as(u16, 2000), cam.exposure_lines);
    try std.testing.expectEqual(@as(u16, 768), cam.ana_gain_reg);
    try std.testing.expectEqual(@as(u16, 0x0200), cam.dig_gain_q8);
    try std.testing.expectEqual(@as(u8, 0x00), mock_i2c.getReg(i2c_addr, Reg.grouped_param_hold).?);

    try cam.startStreaming();
    try std.testing.expect(cam.streaming);
    try std.testing.expectEqual(@as(u8, 0x01), mock_i2c.getReg(i2c_addr, Reg.mode_select).?);
    try cam.powerOff();
    try std.testing.expect(!cam.streaming);
    try std.testing.expect(!cam.powered);
    try std.testing.expectEqual(@as(u8, 0x00), mock_i2c.getReg(i2c_addr, Reg.mode_select).?);
}

test "parsePdafPacket computes confidence-weighted Q4 phase and rejects bad length" {
    try std.testing.expectError(error.InvalidPdafPacket, parsePdafPacket(&.{}, 64));
    try std.testing.expectError(error.InvalidPdafPacket, parsePdafPacket(&.{ 0, 1, 2 }, 64));

    var pkt: [12]u8 = undefined;
    std.mem.writeInt(u16, pkt[0..2], 200, .big);
    std.mem.writeInt(i16, pkt[2..4], 32, .big);
    std.mem.writeInt(u16, pkt[4..6], 100, .big);
    std.mem.writeInt(i16, pkt[6..8], 64, .big);
    std.mem.writeInt(u16, pkt[8..10], 20, .big);
    std.mem.writeInt(i16, pkt[10..12], -500, .big);

    const summary = try parsePdafPacket(&pkt, 64);
    try std.testing.expectEqual(@as(u16, 2), summary.valid_zones);
    try std.testing.expectEqual(@as(u16, 150), summary.confidence);
    try std.testing.expectEqual(@as(i16, 42), summary.phase_q4);
}
