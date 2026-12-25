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
pub const als_curve = @import("als_curve.zig");
pub const motion = @import("motion.zig");
pub const fault_detector = @import("fault_detector.zig");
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
pub const PerceptualFrontlightCurve = als_curve.PerceptualFrontlightCurve;
pub const TapDetector = motion.TapDetector;
pub const TiltDetector = motion.TiltDetector;
pub const FreefallDebouncer = motion.FreefallDebouncer;
pub const HystereticOrientationTracker = motion.HystereticOrientationTracker;
pub const StuckRegisterDetector = fault_detector.StuckRegisterDetector;
pub const SensorCalibration = calibration.SensorCalibration;
pub const SensorHub = sensor_hub.SensorHub;

test {
    _ = bus;
    _ = mock;
    _ = tt21100;
    _ = hall_cover;
    _ = als;
    _ = accel;
    _ = als_curve;
    _ = motion;
    _ = fault_detector;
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

test "phase 3 integration: SensorHub perceptual ALS curve, stuck-register isolation, and pocket-wake lockout" {
    var i2c_mock = mock.MockI2c{};
    const i2c = i2c_mock.interface();

    const tp_dev = i2c_mock.addDevice(tt21100.default_addr);
    tp_dev.stream_mode = true;

    const als_dev = i2c_mock.addDevice(als.default_addr);
    als_dev.word16_be_mode = true;
    als_dev.setReg16Be(als.reg.device_id, 0x0121);
    const dark_raw = als.encodeRawResult(0, 1000, 1); // ~0.437 lux (dark pocket)
    als_dev.setReg16Be(als.reg.result_h, dark_raw.hi);
    als_dev.setReg16Be(als.reg.result_l, dark_raw.lo);

    // Accel returns all-zero stuck rail to trigger stuck_register_fault after 3 polls.
    const acc_dev = i2c_mock.addDevice(accel.default_addr);
    acc_dev.setReg8(accel.reg.who_am_i, accel.expected_who_am_i);
    acc_dev.setReg16Le(accel.reg.out_x_l + 0, 0);
    acc_dev.setReg16Le(accel.reg.out_x_l + 2, 0);
    acc_dev.setReg16Le(accel.reg.out_x_l + 4, 0);

    var cover_pin = mock.MockGpio{ .level = .high }; // open initially so ALS seeds dark lux
    var tp_pwr = mock.MockGpio{ .level = .low };
    var tp_xres = mock.MockGpio{ .level = .low };
    var tp_int = mock.MockGpio{ .level = .high };
    var clk = mock.MockClock{ .now_ms = 100 };

    var cover = try HallCover.init(cover_pin.interface(), clk.interface(), .{
        .pocket_lockout_enabled = true,
        .pocket_dark_lux_max = 2,
    });
    _ = try cover.syncInitial();
    var tp = Tt21100.init(i2c, clk.interface(), tt21100.default_addr, tp_pwr.interface(), tp_xres.interface(), tp_int.interface(), .{});
    try tp.powerOn();
    var light = Opt4001.init(i2c, als.default_addr, null);
    var acc = Lis2dtw12.init(i2c, clk.interface(), accel.default_addr);

    var hub = SensorHub.init(&tp, &cover, &light, &acc, .{}, .{
        .als_interval_ms = 50,
        .accel_interval_ms = 20,
        .use_perceptual_curve = true,
        .enable_motion_gestures = true,
        .enable_stuck_detector = true,
        .stuck_detector_cfg = .{ .stuck_rail_threshold = 3 },
    });

    // Poll 3 times: ALS commits perceptual dark frontlight target, accel trips stuck_low_zero fault.
    var saw_fl = false;
    var saw_stuck = false;
    for (0..3) |_| {
        const batch = hub.poll(clk.now_ms);
        for (batch.slice()) |ev| {
            switch (ev) {
                .auto_frontlight_target => saw_fl = true,
                .stuck_register_fault => |sf| {
                    if (sf.sensor == .accel and sf.kind == .bus_stuck_low_zero) saw_stuck = true;
                },
                else => {},
            }
        }
        clk.advance(60);
    }
    try std.testing.expect(saw_fl);
    try std.testing.expect(saw_stuck);
    try std.testing.expect(!hub.isHealthy(.accel));
    try std.testing.expectEqual(fault_detector.FaultKind.bus_stuck_low_zero, hub.stuckFault(.accel));
    try std.testing.expect(hub.isHealthy(.als));

    // Close cover, then reopen while last_ambient_lux == 0 -> DRV5032 pocket-wake lockout triggers.
    cover_pin.level = .low;
    _ = hub.poll(clk.now_ms);
    clk.advance(120);
    _ = hub.poll(clk.now_ms);
    try std.testing.expect(cover.isClosed());

    clk.advance(150);
    cover_pin.level = .high;
    _ = hub.poll(clk.now_ms);
    clk.advance(60);
    const b_lock = hub.poll(clk.now_ms);
    var saw_lockout = false;
    for (b_lock.slice()) |ev| {
        if (ev == .cover_wake_locked_out) saw_lockout = true;
    }
    try std.testing.expect(saw_lockout);
    try std.testing.expect(!tp.powered);
}
