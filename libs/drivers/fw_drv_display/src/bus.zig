//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Canonical freestanding hardware bus traits (`I2cBus`, `GpioPin`, `PwmOut`,
//! `Clock`) re-exported directly from `fw_if.drv_bus` so display/frontlight/
//! flash IC drivers share one wire-compatible contract with `ra8_io` / `ra8_hal`.

const std = @import("std");
const drv_bus = @import("fw_if").drv_bus;

pub const I2cError = drv_bus.I2cError;
pub const GpioError = drv_bus.GpioError;
pub const GpioLevel = drv_bus.GpioLevel;
pub const PwmError = drv_bus.PwmError;
pub const max_duty_bps = drv_bus.max_duty_bps;
pub const I2cBus = drv_bus.I2cBus;
pub const GpioPin = drv_bus.GpioPin;
pub const PwmOut = drv_bus.PwmOut;
pub const Clock = drv_bus.Clock;
pub const PowerGatedI2cBus = drv_bus.PowerGatedI2cBus;

test "bus traits reject zero-length I2C transfers and out-of-range PWM values" {
    const Dummy = struct {
        i2c_calls: usize = 0,
        pwm_calls: usize = 0,

        fn i2cWrite(ctx: *anyopaque, _: u7, _: []const u8) I2cError!void {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.i2c_calls += 1;
        }
        fn i2cRead(ctx: *anyopaque, _: u7, _: []u8) I2cError!void {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.i2c_calls += 1;
        }
        fn i2cWriteRead(ctx: *anyopaque, _: u7, _: []const u8, _: []u8) I2cError!void {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.i2c_calls += 1;
        }
        fn pwmFreq(ctx: *anyopaque, _: u32) PwmError!void {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.pwm_calls += 1;
        }
        fn pwmDuty(ctx: *anyopaque, _: u16) PwmError!void {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.pwm_calls += 1;
        }
    };

    var dummy = Dummy{};
    const i2c = I2cBus{
        .ctx = &dummy,
        .vtable = &.{
            .write = Dummy.i2cWrite,
            .read = Dummy.i2cRead,
            .writeRead = Dummy.i2cWriteRead,
        },
    };
    const pwm = PwmOut{
        .ctx = &dummy,
        .vtable = &.{
            .setFrequencyHz = Dummy.pwmFreq,
            .setDutyBps = Dummy.pwmDuty,
        },
    };

    var empty_rx: [0]u8 = .{};
    try std.testing.expectError(error.InvalidLength, i2c.write(0x68, &.{}));
    try std.testing.expectError(error.InvalidLength, i2c.read(0x68, &empty_rx));
    try std.testing.expectError(error.InvalidLength, i2c.writeRead(0x68, &.{0x00}, &empty_rx));
    try std.testing.expectEqual(@as(usize, 0), dummy.i2c_calls);

    try std.testing.expectError(error.InvalidFrequency, pwm.setFrequencyHz(0));
    try std.testing.expectError(error.InvalidDuty, pwm.setDutyBps(10_001));
    try std.testing.expectEqual(@as(usize, 0), dummy.pwm_calls);
}
