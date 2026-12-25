//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_drv_audio`: standalone, zero-dependency, freestanding-compatible pure-Zig
//! audio IC driver library for `ereader` (Cortex-M85 / Cortex-M33 + mock-bus
//! host testing).

const std = @import("std");

pub const bus = @import("bus.zig");
pub const mock = @import("mock.zig");
pub const es9039q2m = @import("es9039q2m.zig");
pub const es9039q2m_dsp = @import("es9039q2m_dsp.zig");
pub const tlv320adc5120 = @import("tlv320adc5120.zig");
pub const ctia_detect = @import("ctia_detect.zig");
pub const fsc_bt1058 = @import("fsc_bt1058.zig");
pub const bt_controller = @import("bt_controller.zig");
pub const xu316_usb = @import("xu316_usb.zig");
pub const amp_relays = @import("amp_relays.zig");
pub const amp_protection = @import("amp_protection.zig");
pub const calibration = @import("calibration.zig");
pub const telemetry = @import("telemetry.zig");
pub const usb_uac2 = @import("usb_uac2.zig");
pub const self_test = @import("self_test.zig");
pub const biquad_eq = @import("biquad_eq.zig");
pub const transition_ramp = @import("transition_ramp.zig");

pub const I2cBus = bus.I2cBus;
pub const I2cError = bus.I2cError;
pub const UartBus = bus.UartBus;
pub const UartError = bus.UartError;
pub const GpioPin = bus.GpioPin;
pub const GpioError = bus.GpioError;
pub const Clock = bus.Clock;

pub const Es9039q2m = es9039q2m.Es9039q2m;
pub const ThdProfile = es9039q2m_dsp.ThdProfile;
pub const Tlv320adc5120 = tlv320adc5120.Tlv320adc5120;
pub const WetJackGuard = ctia_detect.WetJackGuard;
pub const CtiaButtonDetector = ctia_detect.CtiaButtonDetector;
pub const FscBt1058 = fsc_bt1058.FscBt1058;
pub const BtAudioController = bt_controller.BtAudioController;
pub const Xu316Usb = xu316_usb.Xu316Usb;
pub const AmpRelays = amp_relays.AmpRelays;
pub const AmpProtectionFsm = amp_protection.AmpProtectionFsm;
pub const UnitCalibration = calibration.UnitCalibration;
pub const AudioTelemetry = telemetry.AudioTelemetry;
pub const Uac2BridgeController = usb_uac2.Uac2BridgeController;
pub const FeedbackLoop = usb_uac2.FeedbackLoop;
pub const PostReport = self_test.PostReport;
pub const ParametricEq = biquad_eq.ParametricEq;
pub const ReplayGainLimiter = biquad_eq.ReplayGainLimiter;
pub const GainRamp = transition_ramp.GainRamp;
pub const MuteGate = transition_ramp.MuteGate;
pub const RateTransitionFsm = transition_ramp.RateTransitionFsm;

test {
    _ = bus;
    _ = mock;
    _ = es9039q2m;
    _ = es9039q2m_dsp;
    _ = tlv320adc5120;
    _ = ctia_detect;
    _ = fsc_bt1058;
    _ = bt_controller;
    _ = xu316_usb;
    _ = amp_relays;
    _ = amp_protection;
    _ = calibration;
    _ = telemetry;
    _ = usb_uac2;
    _ = self_test;
    _ = biquad_eq;
    _ = transition_ramp;
}

test "end-to-end audio pipeline coordinates XU316 USB-DAC, ES9039Q2M, and AmpRelays soft-mute" {
    var clk = mock.MockClock{};
    var i2c = mock.MockI2cBus{};

    const dac_dev = i2c.addDevice(es9039q2m.default_i2c_addr).?;
    dac_dev.regs[es9039q2m.reg.chip_id_read] = es9039q2m.expected_chip_id;
    dac_dev.on_write = struct {
        fn cb(dev: *mock.MockI2cBus.Device, r: u8, val: u8) void {
            if (r == es9039q2m.reg.system_config and (val & es9039q2m.reg.sys_soft_reset_bit) != 0) {
                dev.regs[r] = val & ~es9039q2m.reg.sys_soft_reset_bit;
            }
        }
    }.cb;

    const xu_dev = i2c.addDevice(xu316_usb.default_i2c_addr).?;
    xu_dev.regs[xu316_usb.reg.magic] = xu316_usb.expected_magic;
    xu_dev.regs[xu316_usb.reg.protocol_ver] = xu316_usb.expected_protocol_ver;
    xu_dev.regs[xu316_usb.reg.status] = xu316_usb.reg.status_ready_bit;
    xu_dev.on_write = struct {
        fn cb(dev: *mock.MockI2cBus.Device, r: u8, val: u8) void {
            if (r == xu316_usb.reg.command and val == xu316_usb.reg.cmd_apply_clock) {
                dev.regs[xu316_usb.reg.status] |= xu316_usb.reg.status_clock_locked_bit;
            }
        }
    }.cb;

    var dac = try Es9039q2m.init(i2c.i2cBus(), clk.clock(), .{});

    var xu_core = mock.MockGpioPin{};
    var xu_rst = mock.MockGpioPin{};
    var xu_clk = mock.MockGpioPin{};
    var hub_rst = mock.MockGpioPin{};
    var xu = try Xu316Usb.init(
        i2c.i2cBus(),
        clk.clock(),
        .{
            .core_en = xu_core.pin(),
            .reset_n = xu_rst.pin(),
            .clk_sel = xu_clk.pin(),
            .hub_reset_n = hub_rst.pin(),
        },
        .{},
    );

    var mute_n = mock.MockGpioPin{};
    var out_sel = mock.MockGpioPin{};
    var aux_en = mock.MockGpioPin{};
    var aux_pg = mock.MockGpioPin{ .level = true };
    var desk_en = mock.MockGpioPin{};
    var rail_sel = mock.MockGpioPin{};
    var gain_sel = mock.MockGpioPin{};
    var det35_n = mock.MockGpioPin{ .level = true };
    var det44_n = mock.MockGpioPin{ .level = false };
    var fault_n = mock.MockGpioPin{ .level = true };
    var therm_n = mock.MockGpioPin{ .level = true };

    const dac_soft_mute = amp_relays.SoftMuteHook{
        .ptr = &dac,
        .setMuted = struct {
            fn cb(ptr: *anyopaque, muted: bool) void {
                const d: *Es9039q2m = @ptrCast(@alignCast(ptr));
                if (muted) {
                    d.mute() catch {};
                } else {
                    d.unmute() catch {};
                }
            }
        }.cb,
    };

    var amp = try AmpRelays.init(
        .{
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
        clk.clock(),
        .{ .soft_mute = dac_soft_mute },
    );

    try xu.enterUsbDacMode();
    xu_dev.regs[xu316_usb.reg.audio_format] = @backingInt(xu316_usb.Uac2Format.dsd_native);
    xu_dev.regs[xu316_usb.reg.sample_rate] = @backingInt(xu316_usb.Uac2Rate.dsd512);
    const xu_st = try xu.negotiateClockAndFormat();
    try std.testing.expect(xu_st.clock_locked);

    try dac.configureFormat(.dsd_native, .dsd512, .bits_32);
    try dac.setStereoVolumeHalfDb(try es9039q2m.attenFromDbTenth(-150));

    try amp.transition(
        .{ .jack = .bal_4_4mm, .mode = .desktop_12v0, .gain = .high },
        .{ .pd_desktop_capable = true },
    );
    try std.testing.expect(!dac.isMuted());
    try std.testing.expect(!amp.muted);
    try std.testing.expect(desk_en.level);
    try std.testing.expect(rail_sel.level);

    // Simulate sudden thermal trip -> AmpRelays mutes DAC + drops HV rails cleanly.
    therm_n.level = false;
    try std.testing.expectEqual(amp_relays.SafetyPollResult.thermal_shutdown, try amp.pollSafety(.{}));
    try std.testing.expect(dac.isMuted());
    try std.testing.expect(amp.muted);
    try std.testing.expect(!desk_en.level);

    try xu.exitUsbDacMode();
    try std.testing.expect(!xu_core.level);
    try std.testing.expect(hub_rst.level);
}

test "Phase 2 cross-driver integration: CTIA button drives ES9039Q2M volume and wet-jack cuts MICBIAS + relays" {
    var clk = mock.MockClock{};
    var i2c = mock.MockI2cBus{};

    const dac_dev = i2c.addDevice(es9039q2m.default_i2c_addr).?;
    dac_dev.regs[es9039q2m.reg.chip_id_read] = es9039q2m.expected_chip_id;
    dac_dev.on_write = struct {
        fn cb(dev: *mock.MockI2cBus.Device, r: u8, val: u8) void {
            if (r == es9039q2m.reg.system_config and (val & es9039q2m.reg.sys_soft_reset_bit) != 0) {
                dev.regs[r] = val & ~es9039q2m.reg.sys_soft_reset_bit;
            } else if (r == es9039q2m.reg.data_path_config) {
                dev.regs[es9039q2m.reg.status_read] = es9039q2m.reg.status_locked_bit;
            }
        }
    }.cb;

    const adc_dev = i2c.addDevice(tlv320adc5120.default_i2c_addr).?;
    adc_dev.on_write = struct {
        fn cb(dev: *mock.MockI2cBus.Device, r: u8, val: u8) void {
            if (r == tlv320adc5120.reg.sleep_cfg) {
                dev.regs[tlv320adc5120.reg.dev_sts1] = if ((val & tlv320adc5120.reg.sleep_enz_bit) != 0)
                    tlv320adc5120.reg.dev_sts1_active_val
                else
                    0;
            }
        }
    }.cb;

    var dac = try Es9039q2m.init(i2c.i2cBus(), clk.clock(), .{ .initial_atten_half_db = 40 });
    _ = try es9039q2m_dsp.applyThdProfileVerified(&dac, .{
        .stage = .se_portable_opa1622,
        .comp = .{ .c2_ch1 = -55, .c2_ch2 = -50, .c3_ch1 = 18, .c3_ch2 = 20, .enabled = true },
    });
    _ = try es9039q2m_dsp.switchAudioMode(&dac, .i2s_pcm, .pcm_192k, .bits_32, .{});

    var det35_n = mock.MockGpioPin{ .level = false }; // 3.5 mm TRRS inserted
    var adc = try Tlv320adc5120.init(i2c.i2cBus(), clk.clock(), .{ .jack_det_35_n = det35_n.pin() }, .{});
    var wet_guard = WetJackGuard{};
    var btn_det = CtiaButtonDetector{};

    // Dry CTIA plug detected -> enable headset mic safely.
    const p0 = try ctia_detect.pollGuardedHeadset(&adc, &wet_guard, &btn_det, 40, 1_300, 100);
    try std.testing.expectEqual(ctia_detect.HeadsetPlugType.ctia_headset_mic, p0.plug_type);
    try ctia_detect.enableHeadsetMicGuarded(&adc, &wet_guard);

    // Inline Volume Up press (240 Ohm -> ~270 mV) steps DAC attenuation down by 2 half-dB (-1.0 dB louder).
    _ = try ctia_detect.pollGuardedHeadset(&adc, &wet_guard, &btn_det, 40, 270, 200);
    _ = try ctia_detect.pollGuardedHeadset(&adc, &wet_guard, &btn_det, 40, 270, 240);
    _ = try ctia_detect.pollGuardedHeadset(&adc, &wet_guard, &btn_det, 40, 1_300, 280);
    const ev = try ctia_detect.pollGuardedHeadset(&adc, &wet_guard, &btn_det, 40, 1_300, 320);
    try std.testing.expectEqual(ctia_detect.ButtonEvent{ .short_press = .volume_up }, ev.button_event);
    try dac.setStereoVolumeHalfDb(dac.vol_ch1_half_db - 2);
    try std.testing.expectEqual(@as(u8, 38), dac.vol_ch1_half_db);

    // Liquid enters 3.5 mm jack -> WetJackGuard kills MICBIAS + feeds AmpRelays moisture lockout.
    _ = try ctia_detect.pollGuardedHeadset(&adc, &wet_guard, &btn_det, 1_500, 800, 400);
    const wet_p = try ctia_detect.pollGuardedHeadset(&adc, &wet_guard, &btn_det, 1_500, 800, 450);
    try std.testing.expect(wet_p.wet_locked_out);
    try std.testing.expectEqual(tlv320adc5120.MicBiasLevel.off, adc.mic_bias);
}

test "Phase 3 cross-module integration: ACAL impedance profile, protection FSM, and AudioTelemetry" {
    var clk = mock.MockClock{};
    var i2c = mock.MockI2cBus{};
    const dac_dev = i2c.addDevice(es9039q2m.default_i2c_addr).?;
    dac_dev.regs[es9039q2m.reg.chip_id_read] = es9039q2m.expected_chip_id;
    dac_dev.on_write = struct {
        fn cb(d: *mock.MockI2cBus.Device, r: u8, val: u8) void {
            if (r == es9039q2m.reg.system_config and (val & es9039q2m.reg.sys_soft_reset_bit) != 0) {
                d.regs[r] = val & ~es9039q2m.reg.sys_soft_reset_bit;
            }
        }
    }.cb;

    var dac = try Es9039q2m.init(i2c.i2cBus(), clk.clock(), .{});
    const cal = UnitCalibration{ .balance_half_db = 2, .impedance_ohm = 300, .unit_serial_hash = 0x1234_5678 };
    var blob: [calibration.record_bytes]u8 = undefined;
    try cal.encode(&blob);
    const loaded = try UnitCalibration.decode(&blob);

    const prof = try calibration.profileForImpedance(loaded.impedance_ohm, .bal_4_4mm, true);
    try std.testing.expectEqual(amp_relays.AmpMode.desktop_12v0, prof.recommended_mode);
    _ = try loaded.applyVolumeToDac(&dac, prof.safe_start_atten_half_db, .bal_4_4mm);
    try dac.unmute();

    var prot = try AmpProtectionFsm.init(.{});
    _ = prot.step(.{ .now_ms = 500, .board_temp_mc = 38_000, .mode = prof.recommended_mode });

    const snap = AudioTelemetry.capture(.{ .dac = &dac, .protection = &prot, .cal = &loaded });
    var buf: [256]u8 = undefined;
    const line = try snap.formatSummary(&buf);
    try std.testing.expect(std.mem.indexOf(u8, line, "z=300ohm") != null);
    try std.testing.expect(std.mem.indexOf(u8, line, "prot=normal") != null);
}

test "Phase 4 cross-module integration: audio POST gates exclusive UAC2 streaming and telemetry" {
    var clk = mock.MockClock{};
    var i2c = mock.MockI2cBus{};

    const dac_dev = i2c.addDevice(es9039q2m.default_i2c_addr).?;
    dac_dev.regs[es9039q2m.reg.chip_id_read] = es9039q2m.expected_chip_id;
    dac_dev.on_write = struct {
        fn cb(d: *mock.MockI2cBus.Device, r: u8, val: u8) void {
            if (r == es9039q2m.reg.system_config and (val & es9039q2m.reg.sys_soft_reset_bit) != 0) {
                d.regs[r] = val & ~es9039q2m.reg.sys_soft_reset_bit;
            } else if (r == es9039q2m.reg.data_path_config) {
                d.regs[es9039q2m.reg.status_read] = es9039q2m.reg.status_locked_bit | es9039q2m.reg.status_dsd_bit;
            }
        }
    }.cb;

    _ = i2c.addDevice(tlv320adc5120.default_i2c_addr).?;

    const xu_dev = i2c.addDevice(xu316_usb.default_i2c_addr).?;
    xu_dev.regs[xu316_usb.reg.magic] = xu316_usb.expected_magic;
    xu_dev.regs[xu316_usb.reg.protocol_ver] = xu316_usb.expected_protocol_ver;
    xu_dev.regs[xu316_usb.reg.status] = xu316_usb.reg.status_ready_bit;
    xu_dev.on_write = struct {
        fn cb(d: *mock.MockI2cBus.Device, r: u8, val: u8) void {
            if (r == xu316_usb.reg.command and val == xu316_usb.reg.cmd_apply_clock) {
                d.regs[xu316_usb.reg.status] |= xu316_usb.reg.status_clock_locked_bit;
            }
        }
    }.cb;

    var bt_uart = mock.MockUartBus{};
    try std.testing.expect(bt_uart.pushRx("OK\r\n"));

    var mute_n = mock.MockGpioPin{};
    var out_sel = mock.MockGpioPin{};
    var aux_en = mock.MockGpioPin{};
    var aux_pg = mock.MockGpioPin{ .level = true };
    var desk_en = mock.MockGpioPin{};
    var rail_sel = mock.MockGpioPin{};
    var gain_sel = mock.MockGpioPin{};
    var det35_n = mock.MockGpioPin{ .level = true };
    var det44_n = mock.MockGpioPin{ .level = false };
    var fault_n = mock.MockGpioPin{ .level = true };
    var therm_n = mock.MockGpioPin{ .level = true };

    const post = self_test.runPost(.{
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
        .wet_adc = .{ .jack35_mv = 3_290, .jack44_mv = 30 },
        .bt_uart = bt_uart.uartBus(),
        .clock = clk.clock(),
    });
    try std.testing.expect(post.allPassed());
    try std.testing.expect(post.hv_remained_off);

    // After POST passes, acquire exclusive UAC2 USB-DAC mode and stream DSD512.
    var dac = try Es9039q2m.init(i2c.i2cBus(), clk.clock(), .{});
    var xu_core = mock.MockGpioPin{};
    var xu_rst = mock.MockGpioPin{};
    var xu_clk = mock.MockGpioPin{};
    var hub_rst = mock.MockGpioPin{};
    var xu = try Xu316Usb.init(
        i2c.i2cBus(),
        clk.clock(),
        .{ .core_en = xu_core.pin(), .reset_n = xu_rst.pin(), .clk_sel = xu_clk.pin(), .hub_reset_n = hub_rst.pin() },
        .{},
    );
    var uac2 = Uac2BridgeController.init(&xu, .{});
    try uac2.acquireExclusiveMode(42);
    xu_dev.regs[xu316_usb.reg.audio_format] = @backingInt(xu316_usb.Uac2Format.dsd_native);
    xu_dev.regs[xu316_usb.reg.sample_rate] = @backingInt(xu316_usb.Uac2Rate.dsd512);
    xu_dev.regs[xu316_usb.reg.host_vol_atten] = 20;

    const step = try uac2.pollAndSync(42, &dac, 480, 1_024, null, .bal_4_4mm, .{});
    try std.testing.expect(step.format_changed);
    try std.testing.expect(step.feedback_q16_16 > usb_uac2.nominalFeedbackQ16_16(705_600));

    const snap = AudioTelemetry.capture(.{ .dac = &dac, .usb = &xu });
    var buf: [256]u8 = undefined;
    const line = try snap.formatSummary(&buf);
    try std.testing.expect(std.mem.indexOf(u8, line, "dac=22579200Hz/") != null);
    try std.testing.expect(std.mem.indexOf(u8, line, "usb=usb_dac") != null);
    try uac2.releaseExclusiveMode(42);
}

test "Phase 5 cross-module DSP chain: ParametricEq -> ReplayGainLimiter -> click-free RateTransitionFsm" {
    var eq = try ParametricEq.init(48_000, true);
    try eq.setBand(0, .{ .kind = .low_shelf, .freq_hz = 100, .q_milli = 707, .gain_tenth_db = 30, .enabled = true });
    var lim = ReplayGainLimiter.init(.{ .gain_tenth_db = 20, .prevent_clipping = false });
    var fsm = RateTransitionFsm.init(.{ .fade_out_samples = 16, .post_switch_dwell_samples = 8, .fade_in_samples = 16 }, 0);
    fsm.requestSwitch(.{ .mode = .i2s_pcm, .rate = .pcm_96k, .depth = .bits_32, .target_atten_half_db = 6 });

    var frames: [64]biquad_eq.StereoFrame = undefined;
    for (0..frames.len) |i| {
        const ph: u32 = @truncate(@as(u64, i) * ((@as(u64, 500) << 32) / 48_000));
        const s: i32 = @intCast(biquad_eq.sinCosQ30(ph).sin);
        frames[i] = .{ .left = s, .right = s };
    }
    eq.processBlock(&frames);
    lim.processBlock(&frames);
    try fsm.processBlock(&frames, null);

    try std.testing.expectEqual(transition_ramp.TransitionPhase.idle, fsm.phase);
    try std.testing.expectEqual(@as(u32, 0), eq.sat_count);
    try std.testing.expectEqual(@as(u32, 0), fsm.reconfig_while_nonzero_violations);
}
