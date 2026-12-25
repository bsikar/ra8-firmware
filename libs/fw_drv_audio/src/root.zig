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
pub const tlv320adc5120 = @import("tlv320adc5120.zig");
pub const fsc_bt1058 = @import("fsc_bt1058.zig");
pub const xu316_usb = @import("xu316_usb.zig");
pub const amp_relays = @import("amp_relays.zig");

pub const I2cBus = bus.I2cBus;
pub const I2cError = bus.I2cError;
pub const UartBus = bus.UartBus;
pub const UartError = bus.UartError;
pub const GpioPin = bus.GpioPin;
pub const GpioError = bus.GpioError;
pub const Clock = bus.Clock;

pub const Es9039q2m = es9039q2m.Es9039q2m;
pub const Tlv320adc5120 = tlv320adc5120.Tlv320adc5120;
pub const FscBt1058 = fsc_bt1058.FscBt1058;
pub const Xu316Usb = xu316_usb.Xu316Usb;
pub const AmpRelays = amp_relays.AmpRelays;

test {
    _ = bus;
    _ = mock;
    _ = es9039q2m;
    _ = tlv320adc5120;
    _ = fsc_bt1058;
    _ = xu316_usb;
    _ = amp_relays;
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
    var det44_n = mock.MockGpioPin{ .level = false }; // 4.4 mm BAL plugged in.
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
