//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Public facade for `fw_drv_sensors`: standalone zero-dep pure-Zig touch,
//! magnetic cover, ambient light, 3-axis accelerometer drivers (`TT21100`,
//! `DRV5032` Hall cover, `OPT4001` ALS, `LIS2DTW12` Accel), CRC-32 `'SCAL'`
//! NVM calibration (`calibration`), and unified fault-isolated `SensorHub`
//! (`sensor_hub`) over allocation-free bus traits (`I2cBus`, `GpioPin`, `Clock`).

const std = @import("std");

pub const bus = @import("bus.zig");
pub const mock = @import("mock.zig");
pub const tt21100 = @import("tt21100.zig");
pub const hall_cover = @import("hall_cover.zig");
pub const als = @import("als.zig");
pub const accel = @import("accel.zig");
pub const calibration = @import("calibration.zig");
pub const sensor_hub = @import("sensor_hub.zig");

pub const BusError = bus.BusError;
pub const I2cBus = bus.I2cBus;
pub const GpioError = bus.GpioError;
pub const GpioLevel = bus.GpioLevel;
pub const GpioPin = bus.GpioPin;
pub const Clock = bus.Clock;

pub const Tt21100 = tt21100.Tt21100;
pub const HallCover = hall_cover.HallCover;
pub const Opt4001 = als.Opt4001;
pub const Lis2dtw12 = accel.Lis2dtw12;
pub const SensorCalibration = calibration.SensorCalibration;
pub const SensorHub = sensor_hub.SensorHub;

test {
    _ = bus;
    _ = mock;
    _ = tt21100;
    _ = hall_cover;
    _ = als;
    _ = accel;
    _ = calibration;
    _ = sensor_hub;
}

test "integration: cover wake enables touch, ALS sets frontlight target, and accel rotates display" {
    var i2c_mock = mock.MockI2c{};
    const i2c = i2c_mock.interface();

    const tp_dev = i2c_mock.addDevice(tt21100.default_addr);
    tp_dev.stream_mode = true;

    const als_dev = i2c_mock.addDevice(als.default_addr);
    als_dev.word16_be_mode = true;
    als_dev.setReg16Be(als.reg.device_id, 0x0121);
    const als_raw = als.encodeRawResult(2, 2000, 1);
    als_dev.setReg16Be(als.reg.result_h, als_raw.hi);
    als_dev.setReg16Be(als.reg.result_l, als_raw.lo);

    const acc_dev = i2c_mock.addDevice(accel.default_addr);
    acc_dev.setReg8(accel.reg.who_am_i, accel.expected_who_am_i);
    acc_dev.setReg16Le(accel.reg.out_x_l + 0, accel.encodeAxisRaw(-980, .g4));
    acc_dev.setReg16Le(accel.reg.out_x_l + 2, accel.encodeAxisRaw(0, .g4));
    acc_dev.setReg16Le(accel.reg.out_x_l + 4, accel.encodeAxisRaw(100, .g4));

    var cover_pin = mock.MockGpio{ .level = .low };
    var tp_pwr = mock.MockGpio{ .level = .low };
    var tp_xres = mock.MockGpio{ .level = .low };
    var tp_int = mock.MockGpio{ .level = .high };
    var clk = mock.MockClock{ .now_ms = 100 };

    var cover = try HallCover.init(cover_pin.interface(), clk.interface(), .{});
    try std.testing.expectEqual(hall_cover.CoverState.closed, try cover.syncInitial());

    var tp = Tt21100.init(i2c, clk.interface(), tt21100.default_addr, tp_pwr.interface(), tp_xres.interface(), tp_int.interface(), .{});
    var light = Opt4001.init(i2c, als.default_addr, null);
    var acc = Lis2dtw12.init(i2c, clk.interface(), accel.default_addr);
    try acc.verifyWhoAmI();
    try acc.configure(.{ .full_scale = .g4 });

    cover_pin.level = .high;
    _ = try cover.poll();
    clk.advance(120);
    const cev = try cover.poll();
    try std.testing.expectEqual(hall_cover.CoverEvent.opened_wake, cev);
    try tp.powerOn();

    const fl = try light.pollFrontlightTarget();
    try std.testing.expect(fl.brightness_permille > 0);
    try std.testing.expect(fl.warm_pwm_permille > fl.cool_pwm_permille);

    _ = try acc.poll();
    clk.advance(400);
    const ares = try acc.poll();
    try std.testing.expectEqual(@as(?accel.Orientation, .landscape_ccw), ares.new_orientation);
    try std.testing.expectEqual(@as(u16, 270), ares.new_orientation.?.rotationDeg());

    cover_pin.level = .low;
    _ = try cover.poll();
    clk.advance(120);
    try std.testing.expectEqual(hall_cover.CoverEvent.closed_sleep, try cover.poll());
    try tp.powerOff();
    try std.testing.expectEqual(GpioLevel.low, tp_pwr.level);
}
