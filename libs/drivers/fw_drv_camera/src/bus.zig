//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig hardware bus traits (`I2cBus`, `GpioPin`, `Clock`, `FlashAssist`)
//! and deterministic mock test doubles for `fw_drv_camera`. Allocation-free and
//! freestanding-safe across host unit tests and Cortex-M85 targets.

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

/// Abstract 7-bit I2C controller interface (matches `fw_drv_power` vtable).
pub const I2cBus = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        write: *const fn (ctx: *anyopaque, addr: u7, data: []const u8) BusError!void,
        read: *const fn (ctx: *anyopaque, addr: u7, buf: []u8) BusError!void,
        writeRead: *const fn (
            ctx: *anyopaque,
            addr: u7,
            write_data: []const u8,
            read_buf: []u8,
        ) BusError!void,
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

    /// Read one 8-bit register using an 8-bit register address (e.g. DW9807).
    pub fn readReg8(self: I2cBus, addr: u7, reg: u8) BusError!u8 {
        var out: [1]u8 = undefined;
        try self.writeRead(addr, &.{reg}, &out);
        return out[0];
    }

    /// Write one 8-bit register using an 8-bit register address.
    pub fn writeReg8(self: I2cBus, addr: u7, reg: u8, val: u8) BusError!void {
        return self.write(addr, &.{ reg, val });
    }

    /// Read one 8-bit register using a 16-bit big-endian CCI address (e.g. IMX708).
    pub fn readReg16Addr8(self: I2cBus, addr: u7, reg: u16) BusError!u8 {
        var addr_buf: [2]u8 = undefined;
        std.mem.writeInt(u16, &addr_buf, reg, .big);
        var out: [1]u8 = undefined;
        try self.writeRead(addr, &addr_buf, &out);
        return out[0];
    }

    /// Write one 8-bit register using a 16-bit big-endian CCI address.
    pub fn writeReg16Addr8(self: I2cBus, addr: u7, reg: u16, val: u8) BusError!void {
        var buf: [3]u8 = undefined;
        std.mem.writeInt(u16, buf[0..2], reg, .big);
        buf[2] = val;
        return self.write(addr, &buf);
    }

    /// Read a big-endian 16-bit value from a 16-bit CCI register address.
    pub fn readReg16Addr16Be(self: I2cBus, addr: u7, reg: u16) BusError!u16 {
        var addr_buf: [2]u8 = undefined;
        std.mem.writeInt(u16, &addr_buf, reg, .big);
        var out: [2]u8 = undefined;
        try self.writeRead(addr, &addr_buf, &out);
        return std.mem.readInt(u16, &out, .big);
    }

    /// Write a big-endian 16-bit value to a 16-bit CCI register address.
    pub fn writeReg16Addr16Be(self: I2cBus, addr: u7, reg: u16, val: u16) BusError!void {
        var buf: [4]u8 = undefined;
        std.mem.writeInt(u16, buf[0..2], reg, .big);
        std.mem.writeInt(u16, buf[2..4], val, .big);
        return self.write(addr, &buf);
    }

    /// Read `out.len` contiguous bytes from a 16-bit CCI register address.
    pub fn readReg16AddrBuf(self: I2cBus, addr: u7, reg: u16, out: []u8) BusError!void {
        var addr_buf: [2]u8 = undefined;
        std.mem.writeInt(u16, &addr_buf, reg, .big);
        return self.writeRead(addr, &addr_buf, out);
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

/// Optional low-light AF assist hook (implemented externally by `tps61052.zig`).
pub const FlashAssist = struct {
    ctx: *anyopaque,
    vtable: *const VTable,

    pub const Error = error{
        HardwareFault,
        ThermalLockout,
    };

    pub const VTable = struct {
        setAssist: *const fn (ctx: *anyopaque, enabled: bool, current_ma: u16) Error!void,
    };

    pub fn setAssist(self: FlashAssist, enabled: bool, current_ma: u16) Error!void {
        return self.vtable.setAssist(self.ctx, enabled, current_ma);
    }
};

/// Deterministic register-backed mock I2C bus supporting both 8-bit (DW9807)
/// and 16-bit (IMX708) register devices on a single shared bus.
pub const MockI2cBus = struct {
    pub const Entry = struct {
        addr: u7 = 0,
        reg: u16 = 0,
        val: u8 = 0,
        used: bool = false,
    };

    pub const TxRecord = struct {
        addr: u7 = 0,
        len: u8 = 0,
        bytes: [8]u8 = @splat(0),
    };

    entries: [128]Entry = @splat(.{}),
    log: [128]TxRecord = @splat(.{}),
    log_len: usize = 0,
    write_count: usize = 0,
    read_count: usize = 0,
    addr16_device: u7 = 0x1A,
    inject_error: ?BusError = null,
    fail_on_addr: ?u7 = null,

    const vtable: I2cBus.VTable = .{
        .write = writeImpl,
        .read = readImpl,
        .writeRead = writeReadImpl,
    };

    pub fn bus(self: *MockI2cBus) I2cBus {
        return .{ .ctx = self, .vtable = &vtable };
    }

    pub fn setReg(self: *MockI2cBus, addr: u7, reg: u16, val: u8) void {
        for (&self.entries) |*e| {
            if (e.used and e.addr == addr and e.reg == reg) {
                e.val = val;
                return;
            }
        }
        for (&self.entries) |*e| {
            if (!e.used) {
                e.* = .{ .addr = addr, .reg = reg, .val = val, .used = true };
                return;
            }
        }
        @panic("MockI2cBus register table full");
    }

    pub fn getReg(self: *const MockI2cBus, addr: u7, reg: u16) ?u8 {
        for (self.entries) |e| {
            if (e.used and e.addr == addr and e.reg == reg) return e.val;
        }
        return null;
    }

    fn recordTx(self: *MockI2cBus, addr: u7, data: []const u8) void {
        if (self.log_len < self.log.len) {
            var rec: TxRecord = .{ .addr = addr, .len = @intCast(@min(data.len, 8)) };
            @memcpy(rec.bytes[0..rec.len], data[0..rec.len]);
            self.log[self.log_len] = rec;
            self.log_len += 1;
        }
    }

    fn checkFault(self: *MockI2cBus, addr: u7) BusError!void {
        if (self.inject_error) |err| {
            if (self.fail_on_addr == null or self.fail_on_addr.? == addr) return err;
        }
    }

    fn writeImpl(ctx: *anyopaque, addr: u7, data: []const u8) BusError!void {
        const self: *MockI2cBus = @ptrCast(@alignCast(ctx));
        try self.checkFault(addr);
        self.write_count += 1;
        self.recordTx(addr, data);
        if (addr == self.addr16_device) {
            if (data.len < 3) return error.InvalidLength;
            const base = std.mem.readInt(u16, data[0..2], .big);
            for (data[2..], 0..) |b, i| {
                self.setReg(addr, base +% @as(u16, @intCast(i)), b);
            }
        } else {
            if (data.len < 2) return error.InvalidLength;
            const base: u16 = data[0];
            for (data[1..], 0..) |b, i| {
                self.setReg(addr, base +% @as(u16, @intCast(i)), b);
            }
        }
    }

    fn readImpl(ctx: *anyopaque, addr: u7, buf: []u8) BusError!void {
        const self: *MockI2cBus = @ptrCast(@alignCast(ctx));
        try self.checkFault(addr);
        self.read_count += 1;
        @memset(buf, 0);
    }

    fn writeReadImpl(ctx: *anyopaque, addr: u7, write_data: []const u8, read_buf: []u8) BusError!void {
        const self: *MockI2cBus = @ptrCast(@alignCast(ctx));
        try self.checkFault(addr);
        self.read_count += 1;
        const base: u16 = if (addr == self.addr16_device) blk: {
            if (write_data.len != 2) return error.InvalidLength;
            break :blk std.mem.readInt(u16, write_data[0..2], .big);
        } else blk: {
            if (write_data.len != 1) return error.InvalidLength;
            break :blk write_data[0];
        };
        for (read_buf, 0..) |*slot, i| {
            slot.* = self.getReg(addr, base +% @as(u16, @intCast(i))) orelse 0;
        }
    }
};

/// Deterministic mock GPIO pin tracking transitions.
pub const MockGpioPin = struct {
    level: GpioLevel = .low,
    writes: usize = 0,
    inject_error: ?GpioError = null,

    const vtable: GpioPin.VTable = .{
        .read = readImpl,
        .write = writeImpl,
    };

    pub fn pin(self: *MockGpioPin) GpioPin {
        return .{ .ctx = self, .vtable = &vtable };
    }

    fn readImpl(ctx: *anyopaque) GpioError!GpioLevel {
        const self: *MockGpioPin = @ptrCast(@alignCast(ctx));
        if (self.inject_error) |err| return err;
        return self.level;
    }

    fn writeImpl(ctx: *anyopaque, level: GpioLevel) GpioError!void {
        const self: *MockGpioPin = @ptrCast(@alignCast(ctx));
        if (self.inject_error) |err| return err;
        self.level = level;
        self.writes += 1;
    }
};

/// Deterministic mock monotonic millisecond clock.
pub const MockClock = struct {
    now_ms: u64 = 0,
    total_delayed_ms: u64 = 0,

    const vtable: Clock.VTable = .{
        .nowMs = nowMsImpl,
        .delayMs = delayMsImpl,
    };

    pub fn clock(self: *MockClock) Clock {
        return .{ .ctx = self, .vtable = &vtable };
    }

    pub fn delayMs(self: *MockClock, ms: u32) void {
        self.now_ms += ms;
        self.total_delayed_ms += ms;
    }

    fn nowMsImpl(ctx: *anyopaque) u64 {
        const self: *MockClock = @ptrCast(@alignCast(ctx));
        return self.now_ms;
    }

    fn delayMsImpl(ctx: *anyopaque, ms: u32) void {
        const self: *MockClock = @ptrCast(@alignCast(ctx));
        self.now_ms += ms;
        self.total_delayed_ms += ms;
    }
};

/// Deterministic mock low-light AF assist flash hook.
pub const MockFlashAssist = struct {
    enabled: bool = false,
    last_current_ma: u16 = 0,
    on_count: usize = 0,
    off_count: usize = 0,
    inject_error: ?FlashAssist.Error = null,

    const vtable: FlashAssist.VTable = .{
        .setAssist = setAssistImpl,
    };

    pub fn assist(self: *MockFlashAssist) FlashAssist {
        return .{ .ctx = self, .vtable = &vtable };
    }

    fn setAssistImpl(ctx: *anyopaque, enabled: bool, current_ma: u16) FlashAssist.Error!void {
        const self: *MockFlashAssist = @ptrCast(@alignCast(ctx));
        if (self.inject_error) |err| return err;
        self.enabled = enabled;
        self.last_current_ma = current_ma;
        if (enabled) {
            self.on_count += 1;
        } else {
            self.off_count += 1;
        }
    }
};

test "MockI2cBus handles 8-bit and 16-bit register addressing and fault injection" {
    var mock: MockI2cBus = .{};
    const i2c = mock.bus();

    try i2c.writeReg16Addr16Be(0x1A, 0x0016, 0x0708);
    try std.testing.expectEqual(@as(u16, 0x0708), try i2c.readReg16Addr16Be(0x1A, 0x0016));

    try i2c.writeReg8(0x0C, 0x02, 0x02);
    try std.testing.expectEqual(@as(u8, 0x02), try i2c.readReg8(0x0C, 0x02));

    mock.inject_error = error.Nack;
    mock.fail_on_addr = 0x0C;
    try std.testing.expectError(error.Nack, i2c.readReg8(0x0C, 0x02));
    try std.testing.expectEqual(@as(u16, 0x0708), try i2c.readReg16Addr16Be(0x1A, 0x0016));
}
