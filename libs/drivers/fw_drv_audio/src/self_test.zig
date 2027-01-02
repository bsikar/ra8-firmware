//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap audio subsystem Power-On Self-Test (POST):
//! - I2C probes `ES9039Q2M` (`0x48`, chip ID `0x39`) and `TLV320ADC5120` (`0x4E`).
//! - Dry relay-safe continuity & safety-pin check WITHOUT EVER energizing
//!   high-voltage desktop rails (`AUDIO_DESK_EN` strictly remains LOW).
//! - Wet-jack ADC voltage sanity range check (`0..3600 mV` + dry/wet reporting).
//! - `FSC-BT1058` non-destructive UART `AT\r\n` -> `OK` echo probe.
//! - `XU316` (`0x42`) I2C magic/version/ready heartbeat check.
//! - Emits compact `PostReport` bitmask + zero-heap summary formatter.

const std = @import("std");
const amp_relays = @import("amp_relays.zig");
const bus = @import("bus.zig");
const ctia_detect = @import("ctia_detect.zig");
const es = @import("es9039q2m.zig");
const fsc = @import("fsc_bt1058.zig");
const mock = @import("mock.zig");
const tlv = @import("tlv320adc5120.zig");
const xu = @import("xu316_usb.zig");

pub const max_valid_adc_mv: u16 = 3_600;

pub const FormatError = error{
    BufferTooSmall,
};

pub const PostChecks = packed struct(u8) {
    dac_i2c: bool = false,
    adc_i2c: bool = false,
    relay_dry_safe: bool = false,
    wet_jack_adc: bool = false,
    bt_at_echo: bool = false,
    xu316_heartbeat: bool = false,
    _reserved: u2 = 0,

    pub fn bits(self: PostChecks) u8 {
        return @bitCast(self);
    }

    pub fn any(self: PostChecks) bool {
        return self.bits() != 0;
    }
};

pub const WetAdcSample = struct {
    jack35_mv: u16 = 3_300,
    jack44_mv: u16 = 3_300,
};

pub const PostInputs = struct {
    i2c: ?bus.I2cBus = null,
    dac_addr: u7 = es.default_i2c_addr,
    adc_addr: u7 = tlv.default_i2c_addr,
    xu316_addr: u7 = xu.default_i2c_addr,
    /// Optional relay pins for non-destructive HV-off dry continuity check.
    relay_pins: ?amp_relays.Pins = null,
    /// Optional live `JACK35_MOIST_ADC` / `JACK44_MOIST_ADC` millivolt samples.
    wet_adc: ?WetAdcSample = null,
    /// Optional Bluetooth UART + Clock for non-destructive `AT\r\n` echo check.
    bt_uart: ?bus.UartBus = null,
    clock: ?bus.Clock = null,
    bt_echo_timeout_ms: u32 = 50,
    /// Probe XU316 heartbeat over I2C (enable when XU316 core is powered).
    probe_xu316: bool = true,
};

pub const PostReport = struct {
    attempted: PostChecks = .{},
    passed: PostChecks = .{},
    failed: PostChecks = .{},
    /// Safety invariant: true only when `AUDIO_DESK_EN` was never energized.
    hv_remained_off: bool = true,
    dac_chip_id: u8 = 0,
    xu_magic: u8 = 0,
    wet_35_detected: bool = false,
    wet_44_detected: bool = false,

    pub fn allPassed(self: *const PostReport) bool {
        return self.hv_remained_off and !self.failed.any() and self.attempted.any();
    }

    pub fn formatSummary(self: *const PostReport, out: []u8) FormatError![]const u8 {
        const verdict: []const u8 = if (self.allPassed()) "PASS" else "FAIL";
        return std.fmt.bufPrint(
            out,
            "POST {s} att=0x{X:0>2} pass=0x{X:0>2} fail=0x{X:0>2} hv_off={d} dac=0x{X:0>2} xu=0x{X:0>2} wet35={d} wet44={d}",
            .{
                verdict,
                self.attempted.bits(),
                self.passed.bits(),
                self.failed.bits(),
                @as(u8, if (self.hv_remained_off) 1 else 0),
                self.dac_chip_id,
                self.xu_magic,
                @as(u8, if (self.wet_35_detected) 1 else 0),
                @as(u8, if (self.wet_44_detected) 1 else 0),
            },
        ) catch return error.BufferTooSmall;
    }
};

/// Runs the non-destructive audio subsystem POST across every provided
/// peripheral handle. Guarantees `AUDIO_DESK_EN` is strictly driven LOW and
/// NEVER energized during testing.
pub fn runPost(in: PostInputs) PostReport {
    var r = PostReport{};

    // 1. ES9039Q2M DAC I2C probe (0x48, chip ID == 0x39).
    if (in.i2c) |i2c| {
        r.attempted.dac_i2c = true;
        if (i2c.readReg(in.dac_addr, es.reg.chip_id_read)) |id| {
            r.dac_chip_id = id;
            if (id == es.expected_chip_id) {
                r.passed.dac_i2c = true;
            } else {
                r.failed.dac_i2c = true;
            }
        } else |_| {
            r.failed.dac_i2c = true;
        }

        // 2. TLV320ADC5120 ADC I2C probe (0x4E, read PAGE_CFG without enabling MICBIAS).
        r.attempted.adc_i2c = true;
        if (i2c.readReg(in.adc_addr, tlv.reg.page_cfg)) |_| {
            r.passed.adc_i2c = true;
        } else |_| {
            r.failed.adc_i2c = true;
        }

        // 6. XU316 I2C heartbeat (0x42: magic == 0x31, ver == 0x01, ready=1, fault=0).
        if (in.probe_xu316) {
            r.attempted.xu316_heartbeat = true;
            const ok = probeXu316(i2c, in.xu316_addr, &r.xu_magic);
            if (ok) {
                r.passed.xu316_heartbeat = true;
            } else {
                r.failed.xu316_heartbeat = true;
            }
        }
    }

    // 3. Dry relay-safe continuity check WITHOUT HV energize.
    if (in.relay_pins) |pins| {
        r.attempted.relay_dry_safe = true;
        if (checkRelayDrySafe(pins, &r.hv_remained_off)) {
            r.passed.relay_dry_safe = true;
        } else {
            r.failed.relay_dry_safe = true;
        }
    }

    // 4. Wet-jack ADC voltage sanity range check.
    if (in.wet_adc) |sample| {
        r.attempted.wet_jack_adc = true;
        var guard35 = ctia_detect.WetJackGuard{};
        var guard44 = ctia_detect.WetJackGuard{};
        const in_range = sample.jack35_mv <= max_valid_adc_mv and sample.jack44_mv <= max_valid_adc_mv;
        const b35 = guard35.classifyMillivolts(sample.jack35_mv);
        const b44 = guard44.classifyMillivolts(sample.jack44_mv);
        r.wet_35_detected = (b35 == .wet_contaminated);
        r.wet_44_detected = (b44 == .wet_contaminated);
        if (in_range and !r.wet_35_detected and !r.wet_44_detected) {
            r.passed.wet_jack_adc = true;
        } else {
            r.failed.wet_jack_adc = true;
        }
    }

    // 5. FSC-BT1058 non-destructive AT echo probe.
    if (in.bt_uart) |uart| {
        if (in.clock) |clk| {
            r.attempted.bt_at_echo = true;
            if (probeBtAtEcho(uart, clk, in.bt_echo_timeout_ms)) {
                r.passed.bt_at_echo = true;
            } else {
                r.failed.bt_at_echo = true;
            }
        }
    }

    return r;
}

fn probeXu316(i2c: bus.I2cBus, addr: u7, out_magic: *u8) bool {
    const magic = i2c.readReg(addr, xu.reg.magic) catch return false;
    out_magic.* = magic;
    if (magic != xu.expected_magic) return false;
    const ver = i2c.readReg(addr, xu.reg.protocol_ver) catch return false;
    if (ver != xu.expected_protocol_ver) return false;
    const st = i2c.readReg(addr, xu.reg.status) catch return false;
    return (st & xu.reg.status_ready_bit) != 0 and (st & xu.reg.status_fault_bit) == 0;
}

fn checkRelayDrySafe(pins: amp_relays.Pins, hv_remained_off: *bool) bool {
    // Strictly enforce muted & HV-off BEFORE dry relay continuity check.
    pins.mute_relay_n.setLow() catch return false;
    pins.desk_en.setLow() catch {
        hv_remained_off.* = false;
        return false;
    };
    pins.hp_rail_sel.setLow() catch return false;
    pins.aux_en.setLow() catch return false;

    const desk_level = pins.desk_en.readBool() catch {
        hv_remained_off.* = false;
        return false;
    };
    if (desk_level) {
        hv_remained_off.* = false;
        return false;
    }

    // Verify hardware fault & thermal alert inputs are deasserted (HIGH = healthy).
    const fault_n_high = pins.fault_n.readBool() catch return false;
    const therm_n_high = pins.therm_alert_n.readBool() catch return false;
    if (!fault_n_high or !therm_n_high) return false;

    // Dry-switch K404/K405 selector HIGH -> readback -> LOW -> readback while muted & HV off.
    pins.out_sel.setHigh() catch return false;
    const sel_hi = pins.out_sel.readBool() catch return false;
    pins.out_sel.setLow() catch return false;
    const sel_lo = pins.out_sel.readBool() catch return false;
    if (!sel_hi or sel_lo) return false;

    // Final invariant confirmation: mute still LOW and HV still LOW.
    const mute_level = pins.mute_relay_n.readBool() catch return false;
    const desk_after = pins.desk_en.readBool() catch {
        hv_remained_off.* = false;
        return false;
    };
    if (desk_after) hv_remained_off.* = false;
    return !mute_level and !desk_after;
}

fn probeBtAtEcho(uart: bus.UartBus, clk: bus.Clock, timeout_ms: u32) bool {
    var parser = fsc.LineParser{};
    uart.writeAll("AT\r\n") catch return false;
    const start = clk.nowMs();
    var byte: [1]u8 = undefined;
    while (true) {
        const n = uart.read(&byte) catch return false;
        if (n == 0) {
            if (clk.elapsedMs(start) >= timeout_ms) return false;
            clk.delayMs(1);
            continue;
        }
        switch (parser.feedByte(byte[0])) {
            .incomplete => {},
            .overflow => return false,
            .line => |line| {
                if (std.mem.eql(u8, line, "OK")) return true;
                if (std.mem.eql(u8, line, "ERROR")) return false;
            },
        }
    }
}

test "Audio POST passes all 6 subsystems without ever energizing HV desktop rail" {
    var clk = mock.MockClock{};
    var i2c = mock.MockI2cBus{};
    const dac_dev = i2c.addDevice(es.default_i2c_addr).?;
    dac_dev.regs[es.reg.chip_id_read] = es.expected_chip_id;
    _ = i2c.addDevice(tlv.default_i2c_addr).?;
    const xu_dev = i2c.addDevice(xu.default_i2c_addr).?;
    xu_dev.regs[xu.reg.magic] = xu.expected_magic;
    xu_dev.regs[xu.reg.protocol_ver] = xu.expected_protocol_ver;
    xu_dev.regs[xu.reg.status] = xu.reg.status_ready_bit;

    var uart = mock.MockUartBus{};
    try std.testing.expect(uart.pushRx("OK\r\n"));

    var mute_n = mock.MockGpioPin{ .level = true };
    var out_sel = mock.MockGpioPin{};
    var aux_en = mock.MockGpioPin{ .level = true };
    var aux_pg = mock.MockGpioPin{ .level = true };
    var desk_en = mock.MockGpioPin{ .level = false };
    var rail_sel = mock.MockGpioPin{};
    var gain_sel = mock.MockGpioPin{};
    var det35_n = mock.MockGpioPin{ .level = true };
    var det44_n = mock.MockGpioPin{ .level = true };
    var fault_n = mock.MockGpioPin{ .level = true };
    var therm_n = mock.MockGpioPin{ .level = true };

    const report = runPost(.{
        .i2c = i2c.i2cBus(),
        .relay_pins = .{
            .mute_relay_n = mute_n.pin(),
            .out_sel = out_sel.pin(),
            .aux_en = aux_en.pin(),
            .aux_pg = aux_pg.pin(),
            .desk_en = desk_en.pin(),
            .hp_rail_sel = rail_sel.pin(),
            .gain_sel = gain_sel.pin(),
            .jack_det_35_n = det35_n.pin(),
            .jack_det_44_n = det44_n.pin(),
            .fault_n = fault_n.pin(),
            .therm_alert_n = therm_n.pin(),
        },
        .wet_adc = .{ .jack35_mv = 3_280, .jack44_mv = 40 },
        .bt_uart = uart.uartBus(),
        .clock = clk.clock(),
    });

    try std.testing.expect(report.allPassed());
    try std.testing.expect(report.hv_remained_off);
    try std.testing.expect(!desk_en.level);
    try std.testing.expect(!mute_n.level);
    try std.testing.expectEqual(@as(u8, 0x3F), report.passed.bits());
    try std.testing.expectEqual(@as(u8, 0x00), report.failed.bits());

    var buf: [160]u8 = undefined;
    const summary = try report.formatSummary(&buf);
    try std.testing.expect(std.mem.startsWith(u8, summary, "POST PASS att=0x3F pass=0x3F fail=0x00 hv_off=1"));
}

test "Audio POST isolates individual DAC, wet-jack, relay fault, BT timeout, and XU316 failures" {
    var clk = mock.MockClock{};
    var i2c = mock.MockI2cBus{};
    const dac_dev = i2c.addDevice(es.default_i2c_addr).?;
    dac_dev.regs[es.reg.chip_id_read] = 0x00; // bad chip ID
    _ = i2c.addDevice(tlv.default_i2c_addr).?;
    // Omit XU316 device -> NACK failure.

    var uart = mock.MockUartBus{}; // empty RX -> BT echo timeout
    var mute_n = mock.MockGpioPin{};
    var out_sel = mock.MockGpioPin{};
    var aux_en = mock.MockGpioPin{};
    var aux_pg = mock.MockGpioPin{ .level = true };
    var desk_en = mock.MockGpioPin{};
    var rail_sel = mock.MockGpioPin{};
    var gain_sel = mock.MockGpioPin{};
    var det35_n = mock.MockGpioPin{ .level = true };
    var det44_n = mock.MockGpioPin{ .level = true };
    var fault_n = mock.MockGpioPin{ .level = false }; // hardware fault asserted!
    var therm_n = mock.MockGpioPin{ .level = true };

    const report = runPost(.{
        .i2c = i2c.i2cBus(),
        .relay_pins = .{
            .mute_relay_n = mute_n.pin(),
            .out_sel = out_sel.pin(),
            .aux_en = aux_en.pin(),
            .aux_pg = aux_pg.pin(),
            .desk_en = desk_en.pin(),
            .hp_rail_sel = rail_sel.pin(),
            .gain_sel = gain_sel.pin(),
            .jack_det_35_n = det35_n.pin(),
            .jack_det_44_n = det44_n.pin(),
            .fault_n = fault_n.pin(),
            .therm_alert_n = therm_n.pin(),
        },
        .wet_adc = .{ .jack35_mv = 1_500, .jack44_mv = 3_900 }, // wet 3.5mm + OOR 4.4mm
        .bt_uart = uart.uartBus(),
        .clock = clk.clock(),
        .bt_echo_timeout_ms = 5,
    });

    try std.testing.expect(!report.allPassed());
    try std.testing.expect(report.hv_remained_off);
    try std.testing.expect(report.failed.dac_i2c);
    try std.testing.expect(report.passed.adc_i2c);
    try std.testing.expect(report.failed.relay_dry_safe);
    try std.testing.expect(report.failed.wet_jack_adc);
    try std.testing.expect(report.wet_35_detected);
    try std.testing.expect(report.failed.bt_at_echo);
    try std.testing.expect(report.failed.xu316_heartbeat);

    var tiny: [8]u8 = undefined;
    try std.testing.expectError(error.BufferTooSmall, report.formatSummary(&tiny));
}
