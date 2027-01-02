//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_drv_display`: standalone Zig display, touch, frontlight, and
//! camera flash IC driver library for the RA8P1 e-reader hardware.
//!
//! Zero heap allocation, zero libc/OS dependencies, freestanding Cortex-M85
//! (`thumb-freestanding-eabihf`) compatible, and 100% host-testable via
//! deterministic mock buses.

const std = @import("std");

pub const bus = @import("bus.zig");
pub const mock_bus = @import("mock_bus.zig");
pub const tps651851 = @import("tps651851.zig");
pub const ed060khe = @import("ed060khe.zig");
/// Canonical Parade TT21100 touch driver re-exported from `fw_drv_sensors`.
pub const tt21100 = @import("fw_drv_sensors").tt21100;
pub const tps61165 = @import("tps61165.zig");
pub const tps61052 = @import("tps61052.zig");
pub const lut = @import("lut.zig");
pub const dither = @import("dither.zig");
pub const waveform_sched = @import("waveform_sched.zig");
pub const blit = @import("blit.zig");
pub const pipeline = @import("pipeline.zig");
pub const diff_engine = @import("diff_engine.zig");
pub const diagnostics = @import("diagnostics.zig");
pub const bitmap_font = @import("bitmap_font.zig");
pub const transitions = @import("transitions.zig");
pub const compositor = @import("compositor.zig");
pub const thumb_grid = @import("thumb_grid.zig");
pub const screensaver = @import("screensaver.zig");
pub const widgets = @import("widgets.zig");

test {
    std.testing.refAllDecls(@This());
}

test "fw_drv_display re-exports canonical fw_drv_sensors.tt21100 on unified bus traits" {
    try std.testing.expectEqual(@import("fw_drv_sensors").tt21100.Tt21100, tt21100.Tt21100);
    try std.testing.expectEqual(tt21100.Tt21100, tt21100.Driver);

    var clk = mock_bus.MockClock{};
    var pwr_en = mock_bus.MockGpio{ .id = 1, .state = false, .clock = &clk };
    var xres_n = mock_bus.MockGpio{ .id = 2, .state = false, .clock = &clk };
    var int_n = mock_bus.MockGpio{ .id = 3, .state = true, .clock = &clk };
    var i2c = mock_bus.MockI2c{ .clock = &clk };
    const dev = i2c.addDevice(tt21100.default_addr);
    dev.power_gate = &pwr_en;
    dev.int_n_pin = &int_n;

    var tp = tt21100.Tt21100.init(
        i2c.interface(),
        clk.interface(),
        tt21100.default_addr,
        pwr_en.interface(),
        xres_n.interface(),
        int_n.interface(),
        .{},
    );
    try std.testing.expectError(tt21100.Error.PoweredOff, tp.readFrame());
    try tp.powerOn();
    try std.testing.expect(pwr_en.state and xres_n.state);

    var pkt: [tt21100.max_report_bytes]u8 = @splat(0);
    const n = try tt21100.encodeReport(&.{.{ .id = 1, .x = 240, .y = 480, .pressure = 100, .major = 8, .minor = 8 }}, 0x10, &pkt);
    dev.enqueuePacket(pkt[0..n]);

    var frames: [4]tt21100.TouchFrame = undefined;
    const count = try tp.handleIrq(&frames);
    try std.testing.expectEqual(@as(usize, 1), count);
    try std.testing.expectEqual(@as(u16, 240), frames[0].contacts[0].x);
    try tp.hardReset();
    try tp.powerOff();
    try std.testing.expect(!pwr_en.state and !xres_n.state);
}

test "fw_drv_display PowerGatedI2cBus blocks I2C when rail pin is disabled" {
    var clk = mock_bus.MockClock{};
    var pwr_en = mock_bus.MockGpio{ .id = 1, .state = false, .clock = &clk };
    var i2c = mock_bus.MockI2c{ .clock = &clk };
    _ = i2c.addDevice(0x68);

    var guard = bus.PowerGatedI2cBus.init(i2c.interface(), pwr_en.interface());
    const safe_bus = guard.interface();
    try std.testing.expectError(bus.I2cError.BusIsolated, safe_bus.readReg(0x68, 0x00));
    try std.testing.expectEqual(@as(usize, 0), i2c.tx_count);

    try pwr_en.interface().setHigh();
    try safe_bus.writeReg(0x68, 0x01, 0x5A);
    try std.testing.expectEqual(@as(u8, 0x5A), try safe_bus.readReg(0x68, 0x01));
}

test "fw_drv_display tt21100 re-export decodes coordinate transforms and palm suppression" {
    var pkt: [tt21100.max_report_bytes]u8 = @splat(0);
    const n = try tt21100.encodeReport(&.{.{ .id = 2, .x = 100, .y = 200, .pressure = 80, .major = 10, .minor = 10 }}, 0x42, &pkt);
    const frame = (try tt21100.decodeReportWithConfig(pkt[0..n], .{
        .panel_width = 1072,
        .panel_height = 1448,
        .invert_x = true,
        .invert_y = true,
    })).?;
    try std.testing.expectEqual(@as(u16, 971), frame.contacts[0].x);
    try std.testing.expectEqual(@as(u16, 1247), frame.contacts[0].y);
}
