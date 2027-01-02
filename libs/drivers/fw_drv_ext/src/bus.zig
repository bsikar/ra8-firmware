//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-dependency freestanding hardware bus traits (`SpiBus`, `I2cBus`,
//! `GpioPin`, `Clock`) shared across all `fw_drv_ext` off-chip IC drivers.
//! All operations are synchronous, bounded, and allocation-free for identical
//! host mock-bus testing and Cortex-M85/M33 freestanding builds.

const std = @import("std");

/// Transport errors returned by `I2cBus` and `SpiBus` implementations.
pub const BusError = error{
    Nack,
    BusBusy,
    ArbitrationLost,
    Timeout,
    IoError,
    InvalidLength,
    BusIsolated,
};

/// Abstract 7-bit I2C controller interface.
pub const I2cBus = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        write: *const fn (ctx: *anyopaque, addr: u7, data: []const u8) BusError!void,
        read: *const fn (ctx: *anyopaque, addr: u7, buf: []u8) BusError!void,
        writeRead: *const fn (ctx: *anyopaque, addr: u7, write_data: []const u8, read_buf: []u8) BusError!void,
    };

    pub fn write(self: I2cBus, addr: u7, data: []const u8) BusError!void {
        if (data.len == 0) return error.InvalidLength;
        return self.vtable.write(self.ctx, addr, data);
    }

    pub fn read(self: I2cBus, addr: u7, buf: []u8) BusError!void {
        if (buf.len == 0) return error.InvalidLength;
        return self.vtable.read(self.ctx, addr, buf);
    }

    pub fn writeRead(self: I2cBus, addr: u7, write_data: []const u8, read_buf: []u8) BusError!void {
        if (write_data.len == 0 or read_buf.len == 0) return error.InvalidLength;
        return self.vtable.writeRead(self.ctx, addr, write_data, read_buf);
    }

    pub fn readReg8(self: I2cBus, addr: u7, reg: u8) BusError!u8 {
        var out: [1]u8 = undefined;
        try self.writeRead(addr, &.{reg}, &out);
        return out[0];
    }

    pub fn writeReg8(self: I2cBus, addr: u7, reg: u8, val: u8) BusError!void {
        return self.write(addr, &.{ reg, val });
    }

    pub fn readBytes(self: I2cBus, addr: u7, reg: u8, buf: []u8) BusError!void {
        return self.writeRead(addr, &.{reg}, buf);
    }

    pub fn readReg16Addr(self: I2cBus, addr: u7, reg: u16, buf: []u8) BusError!void {
        const reg_bytes = [2]u8{ @truncate(reg >> 8), @truncate(reg) };
        return self.writeRead(addr, &reg_bytes, buf);
    }

    pub fn writeReg16AddrByte(self: I2cBus, addr: u7, reg: u16, val: u8) BusError!void {
        const payload = [3]u8{ @truncate(reg >> 8), @truncate(reg), val };
        return self.write(addr, &payload);
    }
};

/// Abstract full-duplex SPI bus transaction interface.
///
/// Each `transfer` call represents a single framed SPI transaction. When an IC
/// driver is given an explicit `cs_pin: ?GpioPin`, it drives CS low before
/// `transfer` and high afterward; otherwise the `SpiBus` implementation owns
/// hardware chip-select framing.
pub const SpiBus = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        /// Full-duplex transfer: `tx.len` must equal `rx.len` and be non-zero.
        transfer: *const fn (ctx: *anyopaque, tx: []const u8, rx: []u8) BusError!void,
    };

    pub fn transfer(self: SpiBus, tx: []const u8, rx: []u8) BusError!void {
        if (tx.len == 0 or tx.len != rx.len) return error.InvalidLength;
        return self.vtable.transfer(self.ctx, tx, rx);
    }

    pub fn write(self: SpiBus, tx: []const u8) BusError!void {
        if (tx.len == 0 or tx.len > 64) return error.InvalidLength;
        var discard: [64]u8 = undefined;
        return self.transfer(tx, discard[0..tx.len]);
    }
};

/// Errors returned by a `GpioPin` implementation.
pub const GpioError = error{
    IoError,
    UnsupportedMode,
};

/// Logical GPIO pin state.
pub const GpioLevel = enum(u1) {
    low = 0,
    high = 1,
};

/// Optional GPIO direction mode for bidirectional strap pins (e.g., GT911 INT).
pub const GpioDirection = enum(u1) {
    input = 0,
    output = 1,
};

/// Abstract digital GPIO pin interface.
pub const GpioPin = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        read: *const fn (ctx: *anyopaque) GpioError!GpioLevel,
        write: *const fn (ctx: *anyopaque, level: GpioLevel) GpioError!void,
        setDirection: ?*const fn (ctx: *anyopaque, dir: GpioDirection) GpioError!void = null,
    };

    pub fn read(self: GpioPin) GpioError!GpioLevel {
        return self.vtable.read(self.ctx);
    }

    pub fn write(self: GpioPin, level: GpioLevel) GpioError!void {
        return self.vtable.write(self.ctx, level);
    }

    pub fn setDirection(self: GpioPin, dir: GpioDirection) GpioError!void {
        const f = self.vtable.setDirection orelse return error.UnsupportedMode;
        return f(self.ctx, dir);
    }

    pub fn isHigh(self: GpioPin) GpioError!bool {
        return (try self.read()) == .high;
    }

    pub fn isLow(self: GpioPin) GpioError!bool {
        return (try self.read()) == .low;
    }
};

/// Abstract monotonic millisecond clock and blocking delay interface.
pub const Clock = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        nowMs: *const fn (ctx: *anyopaque) u64,
        delayMs: *const fn (ctx: *anyopaque, ms: u32) void,
    };

    pub fn nowMs(self: Clock) u64 {
        return self.vtable.nowMs(self.ctx);
    }

    pub fn delayMs(self: Clock, ms: u32) void {
        self.vtable.delayMs(self.ctx, ms);
    }
};

test "I2cBus and SpiBus reject zero-length and mismatched transfers" {
    const Dummy = struct {
        calls: usize = 0,

        fn i2cWrite(ctx: *anyopaque, _: u7, _: []const u8) BusError!void {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.calls += 1;
        }
        fn i2cRead(ctx: *anyopaque, _: u7, _: []u8) BusError!void {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.calls += 1;
        }
        fn i2cWriteRead(ctx: *anyopaque, _: u7, _: []const u8, _: []u8) BusError!void {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.calls += 1;
        }
        fn spiTransfer(ctx: *anyopaque, _: []const u8, _: []u8) BusError!void {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.calls += 1;
        }
    };

    var dummy = Dummy{};
    const i2c = I2cBus{
        .ctx = @ptrCast(&dummy),
        .vtable = &.{
            .write = Dummy.i2cWrite,
            .read = Dummy.i2cRead,
            .writeRead = Dummy.i2cWriteRead,
        },
    };
    const spi = SpiBus{
        .ctx = @ptrCast(&dummy),
        .vtable = &.{ .transfer = Dummy.spiTransfer },
    };

    var empty: [0]u8 = .{};
    var rx2: [2]u8 = .{ 0, 0 };
    try std.testing.expectError(error.InvalidLength, i2c.write(0x51, &.{}));
    try std.testing.expectError(error.InvalidLength, i2c.read(0x51, &empty));
    try std.testing.expectError(error.InvalidLength, i2c.writeRead(0x51, &.{0x00}, &empty));
    try std.testing.expectError(error.InvalidLength, spi.transfer(&.{}, &empty));
    try std.testing.expectError(error.InvalidLength, spi.transfer(&.{0x00}, &rx2));
    try std.testing.expectEqual(@as(usize, 0), dummy.calls);
}
