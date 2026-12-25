//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fixed-buffer, allocation-free mock implementations of `I2cBus`, `GpioPin`,
//! and `Clock` for deterministic sensor unit and integration testing.

const std = @import("std");
const bus = @import("bus.zig");

pub const BusError = bus.BusError;
pub const GpioError = bus.GpioError;
pub const GpioLevel = bus.GpioLevel;

/// Simulated I2C device supporting byte-addressed registers (`LIS2DTW12`),
/// 16-bit big-endian word-addressed registers (`OPT4001`), and raw read packet
/// buffers (`TT21100` HID touch packets).
pub const MockI2cDevice = struct {
    pub const max_stream_bytes: usize = 128;

    addr: u7 = 0,
    present: bool = false,
    isolated: bool = false,
    regs: [256]u8 = @splat(0),
    word16_be_mode: bool = false,
    regs16: [256]u16 = @splat(0),
    stream_mode: bool = false,
    stream_buf: [max_stream_bytes]u8 = @splat(0),
    stream_len: usize = 0,
    stream_pending: bool = false,

    pub fn setReg8(self: *MockI2cDevice, reg: u8, val: u8) void {
        self.regs[reg] = val;
    }

    pub fn setReg16Be(self: *MockI2cDevice, reg: u8, val: u16) void {
        if (self.word16_be_mode) {
            self.regs16[reg] = val;
            return;
        }
        var buf: [2]u8 = undefined;
        std.mem.writeInt(u16, &buf, val, .big);
        self.regs[reg] = buf[0];
        self.regs[reg +% 1] = buf[1];
    }

    pub fn getReg16Be(self: *const MockI2cDevice, reg: u8) u16 {
        if (self.word16_be_mode) return self.regs16[reg];
        return std.mem.readInt(u16, &.{ self.regs[reg], self.regs[reg +% 1] }, .big);
    }

    pub fn setReg16Le(self: *MockI2cDevice, reg: u8, val: u16) void {
        var buf: [2]u8 = undefined;
        std.mem.writeInt(u16, &buf, val, .little);
        self.regs[reg] = buf[0];
        self.regs[reg +% 1] = buf[1];
    }

    pub fn setStreamPacket(self: *MockI2cDevice, payload: []const u8) void {
        const n = @min(payload.len, max_stream_bytes);
        @memcpy(self.stream_buf[0..n], payload[0..n]);
        self.stream_len = n;
        self.stream_pending = true;
    }
};

/// Multi-device deterministic mock I2C bus with fault injection and counters.
pub const MockI2c = struct {
    pub const max_devices: usize = 8;

    devices: [max_devices]MockI2cDevice = @splat(.{}),
    write_count: usize = 0,
    read_count: usize = 0,
    write_read_count: usize = 0,
    fail_next: ?BusError = null,

    pub fn addDevice(self: *MockI2c, addr: u7) *MockI2cDevice {
        for (&self.devices) |*dev| {
            if (dev.present and dev.addr == addr) return dev;
        }
        for (&self.devices) |*dev| {
            if (!dev.present) {
                dev.* = .{ .addr = addr, .present = true };
                return dev;
            }
        }
        @panic("MockI2c device table full");
    }

    pub fn getDevice(self: *MockI2c, addr: u7) ?*MockI2cDevice {
        for (&self.devices) |*dev| {
            if (dev.present and dev.addr == addr) return dev;
        }
        return null;
    }

    pub fn interface(self: *MockI2c) bus.I2cBus {
        return .{
            .ctx = @ptrCast(self),
            .vtable = &vtable,
        };
    }

    const vtable: bus.I2cBus.VTable = .{
        .write = writeImpl,
        .read = readImpl,
        .writeRead = writeReadImpl,
    };

    fn checkFault(self: *MockI2c) BusError!void {
        if (self.fail_next) |err| {
            self.fail_next = null;
            return err;
        }
    }

    fn writeImpl(ctx: *anyopaque, addr: u7, data: []const u8) BusError!void {
        const self: *MockI2c = @ptrCast(@alignCast(ctx));
        self.write_count += 1;
        try self.checkFault();
        const dev = self.getDevice(addr) orelse return BusError.Nack;
        if (dev.isolated) return BusError.BusIsolated;
        if (data.len == 0) return BusError.InvalidLength;

        if (dev.word16_be_mode) {
            if (data.len != 3) return BusError.InvalidLength;
            dev.regs16[data[0]] = std.mem.readInt(u16, data[1..3], .big);
            return;
        }

        const reg = data[0];
        for (data[1..], 0..) |b, i| {
            dev.regs[reg +% @as(u8, @intCast(i))] = b;
        }
    }

    fn readImpl(ctx: *anyopaque, addr: u7, buf: []u8) BusError!void {
        const self: *MockI2c = @ptrCast(@alignCast(ctx));
        self.read_count += 1;
        try self.checkFault();
        const dev = self.getDevice(addr) orelse return BusError.Nack;
        if (dev.isolated) return BusError.BusIsolated;
        if (buf.len == 0) return BusError.InvalidLength;

        if (dev.stream_mode) {
            @memset(buf, 0);
            if (!dev.stream_pending) return;
            const n = @min(buf.len, dev.stream_len);
            @memcpy(buf[0..n], dev.stream_buf[0..n]);
            dev.stream_pending = false;
            return;
        }

        for (buf, 0..) |*slot, i| {
            slot.* = dev.regs[@as(u8, @intCast(i))];
        }
    }

    fn writeReadImpl(ctx: *anyopaque, addr: u7, write_data: []const u8, read_buf: []u8) BusError!void {
        const self: *MockI2c = @ptrCast(@alignCast(ctx));
        self.write_read_count += 1;
        try self.checkFault();
        const dev = self.getDevice(addr) orelse return BusError.Nack;
        if (dev.isolated) return BusError.BusIsolated;
        if (write_data.len == 0) return BusError.InvalidLength;

        const reg = write_data[0];
        if (dev.word16_be_mode) {
            if (read_buf.len != 2) return BusError.InvalidLength;
            std.mem.writeInt(u16, read_buf[0..2], dev.regs16[reg], .big);
            return;
        }

        for (read_buf, 0..) |*slot, i| {
            slot.* = dev.regs[reg +% @as(u8, @intCast(i))];
        }
    }
};

/// Deterministic mock GPIO pin.
pub const MockGpio = struct {
    level: GpioLevel = .high,
    read_count: usize = 0,
    write_count: usize = 0,
    fail_next: ?GpioError = null,

    pub fn interface(self: *MockGpio) bus.GpioPin {
        return .{
            .ctx = @ptrCast(self),
            .vtable = &vtable,
        };
    }

    const vtable: bus.GpioPin.VTable = .{
        .read = readImpl,
        .write = writeImpl,
    };

    fn readImpl(ctx: *anyopaque) GpioError!GpioLevel {
        const self: *MockGpio = @ptrCast(@alignCast(ctx));
        self.read_count += 1;
        if (self.fail_next) |err| {
            self.fail_next = null;
            return err;
        }
        return self.level;
    }

    fn writeImpl(ctx: *anyopaque, level: GpioLevel) GpioError!void {
        const self: *MockGpio = @ptrCast(@alignCast(ctx));
        self.write_count += 1;
        if (self.fail_next) |err| {
            self.fail_next = null;
            return err;
        }
        self.level = level;
    }
};

/// Deterministic mock millisecond clock.
pub const MockClock = struct {
    now_ms: u64 = 0,
    total_delayed_ms: u64 = 0,

    pub fn advance(self: *MockClock, delta_ms: u64) void {
        self.now_ms += delta_ms;
    }

    pub fn interface(self: *MockClock) bus.Clock {
        return .{
            .ctx = @ptrCast(self),
            .vtable = &vtable,
        };
    }

    const vtable: bus.Clock.VTable = .{
        .nowMs = nowMsImpl,
        .delayMs = delayMsImpl,
    };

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

test "mock i2c supports word16 BE, stream packets, isolation, and fault injection" {
    var m = MockI2c{};
    const als = m.addDevice(0x44);
    als.word16_be_mode = true;
    als.setReg16Be(0x11, 0x0121);

    const i2c = m.interface();
    try std.testing.expectEqual(@as(u16, 0x0121), try i2c.readReg16Be(0x44, 0x11));

    const tp = m.addDevice(0x24);
    tp.stream_mode = true;
    tp.isolated = true;
    var buf: [16]u8 = @splat(0);
    try std.testing.expectError(BusError.BusIsolated, i2c.read(0x24, &buf));
    tp.isolated = false;
    tp.setStreamPacket(&.{ 7, 0, 1, 0, 0, 0, 0 });
    try i2c.read(0x24, &buf);
    try std.testing.expectEqual(@as(u8, 0x01), buf[2]);
}
