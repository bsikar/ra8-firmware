//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unified live audio subsystem telemetry snapshot and zero-heap diagnostic /
//! JSON formatters aggregating ES9039Q2M DAC, Omron K404/K405 amp relays,
//! analog protection FSM, TLV320ADC5120 / CTIA wet-jack guard, FSC-BT1058,
//! XU316 USB bridge, and ACAL calibration state.

const std = @import("std");
const amp_protection = @import("amp_protection.zig");
const amp_relays = @import("amp_relays.zig");
const bt_controller = @import("bt_controller.zig");
const calibration = @import("calibration.zig");
const ctia_detect = @import("ctia_detect.zig");
const es = @import("es9039q2m.zig");
const es_dsp = @import("es9039q2m_dsp.zig");
const fsc = @import("fsc_bt1058.zig");
const mock = @import("mock.zig");
const tlv = @import("tlv320adc5120.zig");
const xu = @import("xu316_usb.zig");

pub const FormatError = error{
    BufferTooSmall,
};

pub const CaptureSources = struct {
    dac: ?*const es.Es9039q2m = null,
    relays: ?*const amp_relays.AmpRelays = null,
    protection: ?*const amp_protection.AmpProtectionFsm = null,
    adc: ?*const tlv.Tlv320adc5120 = null,
    wet_guard: ?*const ctia_detect.WetJackGuard = null,
    ctia: ?*const ctia_detect.CtiaButtonDetector = null,
    bt_ctrl: ?*const bt_controller.BtAudioController = null,
    usb: ?*const xu.Xu316Usb = null,
    cal: ?*const calibration.UnitCalibration = null,
};

pub const AudioTelemetry = struct {
    dac_initialized: bool = false,
    dac_muted: bool = true,
    dac_mode: es.InputMode = .i2s_pcm,
    dac_rate_hz: u32 = 0,
    dac_filter: es.FilterPreset = .linear_phase_fast_apodizing,
    vol_ch1_half_db: u8 = 255,
    vol_ch2_half_db: u8 = 255,
    thd_enabled: bool = false,

    output_jack: amp_relays.OutputJack = .none,
    amp_mode: amp_relays.AmpMode = .off,
    amp_gain: amp_relays.Gain = .low,
    rail_mv: u16 = 0,
    amp_muted: bool = true,
    amp_fault: amp_relays.FaultKind = .none,

    protection_state: amp_protection.ProtectionState = .normal,
    last_trip_reason: amp_protection.TripReason = .none,
    trip_count: u8 = 0,
    board_temp_mc: i32 = 25_000,

    adc_source: tlv.InputSource = .none,
    mic_bias: tlv.MicBiasLevel = .off,
    headset_plug: ctia_detect.HeadsetPlugType = .unplugged,
    wet_locked_out: bool = false,
    moist_mv: u16 = 3_300,

    bt_powered: bool = false,
    bt_a2dp: fsc.A2dpState = .disconnected,
    bt_codec: fsc.AudioCodec = .unknown,
    bt_sample_rate_hz: u32 = 0,
    bt_avrcp_volume: u8 = 0,

    usb_mode: xu.BridgeMode = .off,
    usb_mclk_family: xu.MclkFamily = .m49_152_mhz,

    impedance_ohm: u16 = 32,
    balance_half_db: i8 = 0,

    pub fn capture(src: CaptureSources) AudioTelemetry {
        var t = AudioTelemetry{};
        if (src.dac) |d| {
            t.dac_initialized = d.initialized;
            t.dac_muted = d.muted;
            t.dac_mode = d.input_mode;
            t.dac_rate_hz = d.sample_rate.hz();
            t.dac_filter = d.filter;
            t.vol_ch1_half_db = d.vol_ch1_half_db;
            t.vol_ch2_half_db = d.vol_ch2_half_db;
            t.thd_enabled = d.thd.enabled;
        }
        if (src.relays) |r| {
            const snap = r.snapshot();
            t.output_jack = snap.jack;
            t.amp_mode = snap.mode;
            t.amp_gain = snap.gain;
            t.rail_mv = snap.rail_mv;
            t.amp_muted = snap.muted;
            t.amp_fault = snap.fault;
        }
        if (src.protection) |p| {
            t.protection_state = p.state;
            t.last_trip_reason = p.last_trip_reason;
            t.trip_count = p.trip_count;
            t.board_temp_mc = p.last_temp_mc;
        }
        if (src.adc) |a| {
            t.adc_source = a.source;
            t.mic_bias = a.mic_bias;
        }
        if (src.wet_guard) |w| {
            t.wet_locked_out = w.wet_latched;
            t.moist_mv = w.last_mv;
        }
        if (src.ctia) |c| {
            t.headset_plug = c.plug_type;
        }
        if (src.bt_ctrl) |b| {
            const bsnap = b.snapshot();
            t.bt_powered = bsnap.powered;
            t.bt_a2dp = bsnap.a2dp;
            t.bt_codec = bsnap.codec.codec;
            t.bt_sample_rate_hz = bsnap.codec.sample_rate_hz;
            t.bt_avrcp_volume = bsnap.avrcp_volume;
        }
        if (src.usb) |u| {
            t.usb_mode = u.mode;
            t.usb_mclk_family = u.mclk_family;
        }
        if (src.cal) |cal| {
            t.impedance_ohm = cal.impedance_ohm;
            t.balance_half_db = cal.balance_half_db;
        }
        return t;
    }

    /// Formats a compact, zero-heap single-line diagnostic summary.
    pub fn formatSummary(self: *const AudioTelemetry, out: []u8) FormatError![]const u8 {
        const vol1_abs: u16 = @as(u16, self.vol_ch1_half_db) * 5;
        const vol2_abs: u16 = @as(u16, self.vol_ch2_half_db) * 5;
        const temp_neg = self.board_temp_mc < 0;
        const temp_abs: u32 = @intCast(if (temp_neg) -self.board_temp_mc else self.board_temp_mc);
        const temp_whole: u32 = temp_abs / 1_000;
        const temp_tenth: u32 = (temp_abs % 1_000) / 100;
        const temp_sign: []const u8 = if (temp_neg) "-" else "";

        return std.fmt.bufPrint(
            out,
            "jack={s} mode={s} rail={d}mV mute={d} dac={d}Hz/{s} vol=-{d}.{d}/-{d}.{d}dB prot={s} trips={d} temp={s}{d}.{d}C bt={s} usb={s} wet={d} z={d}ohm",
            .{
                @tagName(self.output_jack),
                @tagName(self.amp_mode),
                self.rail_mv,
                @as(u8, if (self.amp_muted or self.dac_muted) 1 else 0),
                self.dac_rate_hz,
                es_dsp.filterInfo(self.dac_filter).short_name,
                vol1_abs / 10,
                vol1_abs % 10,
                vol2_abs / 10,
                vol2_abs % 10,
                @tagName(self.protection_state),
                self.trip_count,
                temp_sign,
                temp_whole,
                temp_tenth,
                @tagName(self.bt_codec),
                @tagName(self.usb_mode),
                @as(u8, if (self.wet_locked_out) 1 else 0),
                self.impedance_ohm,
            },
        ) catch return error.BufferTooSmall;
    }

    /// Formats a zero-heap compact JSON object for MCP / diagnostics consumers.
    pub fn formatJson(self: *const AudioTelemetry, out: []u8) FormatError![]const u8 {
        return std.fmt.bufPrint(
            out,
            "{{\"jack\":\"{s}\",\"amp_mode\":\"{s}\",\"rail_mv\":{d},\"muted\":{s},\"fault\":\"{s}\"," ++
                "\"dac_rate_hz\":{d},\"dac_filter\":\"{s}\",\"vol_ch1_half_db\":{d},\"vol_ch2_half_db\":{d},\"thd\":{s}," ++
                "\"prot\":\"{s}\",\"trips\":{d},\"temp_mc\":{d},\"bt_codec\":\"{s}\",\"usb_mode\":\"{s}\"," ++
                "\"wet\":{s},\"impedance_ohm\":{d},\"balance_half_db\":{d}}}",
            .{
                @tagName(self.output_jack),
                @tagName(self.amp_mode),
                self.rail_mv,
                if (self.amp_muted or self.dac_muted) "true" else "false",
                @tagName(self.amp_fault),
                self.dac_rate_hz,
                es_dsp.filterInfo(self.dac_filter).short_name,
                self.vol_ch1_half_db,
                self.vol_ch2_half_db,
                if (self.thd_enabled) "true" else "false",
                @tagName(self.protection_state),
                self.trip_count,
                self.board_temp_mc,
                @tagName(self.bt_codec),
                @tagName(self.usb_mode),
                if (self.wet_locked_out) "true" else "false",
                self.impedance_ohm,
                self.balance_half_db,
            },
        ) catch return error.BufferTooSmall;
    }
};

test "AudioTelemetry captures live driver state and formats summary and JSON with buffer bounds" {
    var clk = mock.MockClock{};
    var i2c = mock.MockI2cBus{};
    const dac_dev = i2c.addDevice(es.default_i2c_addr).?;
    dac_dev.regs[es.reg.chip_id_read] = es.expected_chip_id;
    dac_dev.on_write = struct {
        fn cb(d: *mock.MockI2cBus.Device, r: u8, val: u8) void {
            if (r == es.reg.system_config and (val & es.reg.sys_soft_reset_bit) != 0) {
                d.regs[r] = val & ~es.reg.sys_soft_reset_bit;
            }
        }
    }.cb;

    var dac = try es.Es9039q2m.init(i2c.i2cBus(), clk.clock(), .{ .initial_atten_half_db = 31 });
    try dac.configureFormat(.i2s_pcm, .pcm_768k, .bits_32);
    try dac.setFilter(.linear_phase_fast);
    try dac.unmute();

    var prot = try amp_protection.AmpProtectionFsm.init(.{});
    _ = prot.step(.{ .now_ms = 50, .board_temp_mc = 36_400, .mode = .desktop_12v0 });

    var uart = mock.MockUartBus{};
    try std.testing.expect(uart.pushRx("OK\r\nOK\r\n+A2DPSTAT=4\r\n+A2DPCODEC=LDAC,96000,24\r\n"));
    var bt = fsc.FscBt1058.init(uart.uartBus(), clk.clock(), .{}, .{});
    try bt.powerOn();
    var bt_ctrl = bt_controller.BtAudioController.init(&bt, .{});
    _ = try bt_ctrl.poll();
    _ = try bt_ctrl.poll();

    var wet = ctia_detect.WetJackGuard{};
    _ = wet.sample(3_290);
    const cal = calibration.UnitCalibration{ .impedance_ohm = 300, .balance_half_db = -2 };

    const snap = AudioTelemetry.capture(.{
        .dac = &dac,
        .protection = &prot,
        .wet_guard = &wet,
        .bt_ctrl = &bt_ctrl,
        .cal = &cal,
    });
    try std.testing.expectEqual(@as(u32, 768_000), snap.dac_rate_hz);
    try std.testing.expectEqual(fsc.AudioCodec.ldac, snap.bt_codec);
    try std.testing.expectEqual(@as(u16, 300), snap.impedance_ohm);
    try std.testing.expectEqual(@as(i32, 36_400), snap.board_temp_mc);

    var sum_buf: [256]u8 = undefined;
    const summary = try snap.formatSummary(&sum_buf);
    try std.testing.expect(std.mem.indexOf(u8, summary, "dac=768000Hz/lin-fast") != null);
    try std.testing.expect(std.mem.indexOf(u8, summary, "vol=-15.5/-15.5dB") != null);
    try std.testing.expect(std.mem.indexOf(u8, summary, "temp=36.4C") != null);
    try std.testing.expect(std.mem.indexOf(u8, summary, "bt=ldac") != null);
    try std.testing.expect(std.mem.indexOf(u8, summary, "z=300ohm") != null);

    var json_buf: [384]u8 = undefined;
    const json_str = try snap.formatJson(&json_buf);
    try std.testing.expect(std.mem.startsWith(u8, json_str, "{\"jack\":\"none\""));
    try std.testing.expect(std.mem.indexOf(u8, json_str, "\"dac_rate_hz\":768000") != null);
    try std.testing.expect(std.mem.endsWith(u8, json_str, "}"));

    var too_small: [16]u8 = undefined;
    try std.testing.expectError(error.BufferTooSmall, snap.formatSummary(&too_small));
    try std.testing.expectError(error.BufferTooSmall, snap.formatJson(&too_small));
}
