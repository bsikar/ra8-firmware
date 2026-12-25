//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig hardware bus traits (`I2cBus`, `GpioPin`, `Clock`) shared across
//! all `fw_drv_power` IC drivers. All operations are synchronous, bounded, and
//! allocation-free so drivers compile identically on host tests and Cortex-M85
//! freestanding targets.

const std = @import("std");

/// Transport errors returned by an `I2cBus` implementation.
pub const BusError = error{
    Nack,
    BusBusy,
    ArbitrationLost,
    Timeout,
    IoError,
    InvalidLength,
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
        return self.vtable.write(self.ctx, addr, data);
    }

    pub fn read(self: I2cBus, addr: u7, buf: []u8) BusError!void {
        return self.vtable.read(self.ctx, addr, buf);
    }

    pub fn writeRead(self: I2cBus, addr: u7, write_data: []const u8, read_buf: []u8) BusError!void {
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

    pub fn readReg16Be(self: I2cBus, addr: u7, reg: u8) BusError!u16 {
        var out: [2]u8 = undefined;
        try self.writeRead(addr, &.{reg}, &out);
        return std.mem.readInt(u16, &out, .big);
    }

    pub fn writeReg16Be(self: I2cBus, addr: u7, reg: u8, val: u16) BusError!void {
        var buf: [3]u8 = undefined;
        buf[0] = reg;
        std.mem.writeInt(u16, buf[1..3], val, .big);
        return self.write(addr, &buf);
    }

    pub fn readReg16Le(self: I2cBus, addr: u7, reg: u8) BusError!u16 {
        var out: [2]u8 = undefined;
        try self.writeRead(addr, &.{reg}, &out);
        return std.mem.readInt(u16, &out, .little);
    }

    pub fn writeReg16Le(self: I2cBus, addr: u7, reg: u8, val: u16) BusError!void {
        var buf: [3]u8 = undefined;
        buf[0] = reg;
        std.mem.writeInt(u16, buf[1..3], val, .little);
        return self.write(addr, &buf);
    }

    pub fn updateReg8(self: I2cBus, addr: u7, reg: u8, clear_mask: u8, set_mask: u8) BusError!u8 {
        const cur = try self.readReg8(addr, reg);
        const next = (cur & ~clear_mask) | set_mask;
        try self.writeReg8(addr, reg, next);
        return next;
    }

    pub fn updateReg16Le(self: I2cBus, addr: u7, reg: u8, clear_mask: u16, set_mask: u16) BusError!u16 {
        const cur = try self.readReg16Le(addr, reg);
        const next = (cur & ~clear_mask) | set_mask;
        try self.writeReg16Le(addr, reg, next);
        return next;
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

/// Abstract digital GPIO pin interface.
pub const GpioPin = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        read: *const fn (ctx: *anyopaque) GpioError!GpioLevel,
        write: *const fn (ctx: *anyopaque, level: GpioLevel) GpioError!void,
    };

    pub fn read(self: GpioPin) GpioError!GpioLevel {
        return self.vtable.read(self.ctx);
    }

    pub fn write(self: GpioPin, level: GpioLevel) GpioError!void {
        return self.vtable.write(self.ctx, level);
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
