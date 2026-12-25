//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig zero-dependency hardware bus traits (`I2cBus`, `GpioPin`,
//! `PwmOut`, `Clock`) shared across all display/touch/frontlight/flash IC
//! drivers. Designed for both deterministic host mock-bus testing and
//! freestanding Cortex-M85 firmware bindings.

const std = @import("std");

/// Errors returned by `I2cBus` implementations.
pub const I2cError = error{
    Nack,
    ArbitrationLost,
    BusError,
    Timeout,
    InvalidLength,
    BusDisabled,
};

/// Errors returned by `GpioPin` implementations.
pub const GpioError = error{
    IoFault,
    PinDisabled,
};

/// Errors returned by `PwmOut` implementations.
pub const PwmError = error{
    InvalidFrequency,
    InvalidDuty,
    PwmDisabled,
    IoFault,
};

/// Maximum PWM duty cycle in basis points (100.00%).
pub const max_duty_bps: u16 = 10_000;

/// Type-erased 7-bit I2C controller bus trait.
pub const I2cBus = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        write: *const fn (ctx: *anyopaque, addr: u7, data: []const u8) I2cError!void,
        read: *const fn (ctx: *anyopaque, addr: u7, buf: []u8) I2cError!void,
        writeRead: *const fn (ctx: *anyopaque, addr: u7, tx: []const u8, rx: []u8) I2cError!void,
    };

    pub fn write(self: I2cBus, addr: u7, data: []const u8) I2cError!void {
        if (data.len == 0) return error.InvalidLength;
        return self.vtable.write(self.ptr, addr, data);
    }

    pub fn read(self: I2cBus, addr: u7, buf: []u8) I2cError!void {
        if (buf.len == 0) return error.InvalidLength;
        return self.vtable.read(self.ptr, addr, buf);
    }

    pub fn writeRead(self: I2cBus, addr: u7, tx: []const u8, rx: []u8) I2cError!void {
        if (tx.len == 0 or rx.len == 0) return error.InvalidLength;
        return self.vtable.writeRead(self.ptr, addr, tx, rx);
    }

    /// Write a single 8-bit value to an 8-bit register address.
    pub fn writeReg(self: I2cBus, addr: u7, reg: u8, val: u8) I2cError!void {
        const frame = [2]u8{ reg, val };
        return self.write(addr, &frame);
    }

    /// Read a single 8-bit value from an 8-bit register address.
    pub fn readReg(self: I2cBus, addr: u7, reg: u8) I2cError!u8 {
        const tx = [1]u8{reg};
        var rx: [1]u8 = undefined;
        try self.writeRead(addr, &tx, &rx);
        return rx[0];
    }

    /// Read a contiguous sequence of bytes starting at an 8-bit register address.
    pub fn readRegs(self: I2cBus, addr: u7, start_reg: u8, buf: []u8) I2cError!void {
        const tx = [1]u8{start_reg};
        return self.writeRead(addr, &tx, buf);
    }
};

/// Type-erased digital GPIO pin trait (input or output).
pub const GpioPin = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        write: *const fn (ctx: *anyopaque, high: bool) GpioError!void,
        read: *const fn (ctx: *anyopaque) GpioError!bool,
    };

    pub fn write(self: GpioPin, high: bool) GpioError!void {
        return self.vtable.write(self.ptr, high);
    }

    pub fn setHigh(self: GpioPin) GpioError!void {
        return self.write(true);
    }

    pub fn setLow(self: GpioPin) GpioError!void {
        return self.write(false);
    }

    pub fn read(self: GpioPin) GpioError!bool {
        return self.vtable.read(self.ptr);
    }
};

/// Type-erased PWM output trait using basis-point duty cycles (`0..10_000`).
pub const PwmOut = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        setFrequencyHz: *const fn (ctx: *anyopaque, freq_hz: u32) PwmError!void,
        setDutyBps: *const fn (ctx: *anyopaque, duty_bps: u16) PwmError!void,
    };

    pub fn setFrequencyHz(self: PwmOut, freq_hz: u32) PwmError!void {
        if (freq_hz == 0) return error.InvalidFrequency;
        return self.vtable.setFrequencyHz(self.ptr, freq_hz);
    }

    pub fn setDutyBps(self: PwmOut, duty_bps: u16) PwmError!void {
        if (duty_bps > max_duty_bps) return error.InvalidDuty;
        return self.vtable.setDutyBps(self.ptr, duty_bps);
    }

    pub fn disable(self: PwmOut) PwmError!void {
        return self.setDutyBps(0);
    }
};

/// Type-erased monotonic millisecond clock and blocking delay trait.
pub const Clock = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        nowMs: *const fn (ctx: *anyopaque) u64,
        delayMs: *const fn (ctx: *anyopaque, ms: u32) void,
    };

    pub fn nowMs(self: Clock) u64 {
        return self.vtable.nowMs(self.ptr);
    }

    pub fn delayMs(self: Clock, ms: u32) void {
        self.vtable.delayMs(self.ptr, ms);
    }
};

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
        .ptr = &dummy,
        .vtable = &.{
            .write = Dummy.i2cWrite,
            .read = Dummy.i2cRead,
            .writeRead = Dummy.i2cWriteRead,
        },
    };
    const pwm = PwmOut{
        .ptr = &dummy,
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
