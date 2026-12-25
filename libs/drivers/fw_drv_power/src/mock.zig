//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Fixed-buffer, allocation-free mock implementations of `I2cBus`, `GpioPin`,
//! and `Clock` for deterministic unit and integration testing.

const std = @import("std");
const bus = @import("bus.zig");

pub const BusError = bus.BusError;
pub const GpioError = bus.GpioError;
pub const GpioLevel = bus.GpioLevel;

/// Simulated I2C target supporting byte registers, 16-bit registers,
/// clear-on-read flags, length-prefixed block registers, and TPS25751S
/// 4CC `I2Cr`/`I2Cw` proxy forwarding to a private downstream device.
pub const MockI2cDevice = struct {
    pub const max_block_bytes: usize = 64;

    addr: u7 = 0,
    present: bool = false,
    regs: [256]u8 = @splat(0),
    clear_on_read: [256]bool = @splat(false),
    /// When true, each 16-bit register index stores 2 bytes in `regs16`.
    word16_mode: bool = false,
    word16_big_endian: bool = false,
    regs16: [256]u16 = @splat(0),
    /// When true, each register stores a length-prefixed block `[len, data...]`.
    block_mode: bool = false,
    block_len: [256]u8 = @splat(0),
    block_data: [256][max_block_bytes]u8 = @splat(@splat(0)),
    /// Optional downstream device bridged via TPS25751S 4CC `I2Cr`/`I2Cw` on `CMD1` (`0x08`).
    proxy_target: ?*MockI2cDevice = null,
    /// Test hook: reject 4CC `CMD1` writes with `"!CMD"`.
    proxy_reject_cmd: bool = false,
    /// Test hook: leave `CMD1` busy (never clears to zero) to exercise timeouts.
    proxy_hang_cmd: bool = false,

    pub fn setReg8(self: *MockI2cDevice, reg: u8, val: u8) void {
        self.regs[reg] = val;
    }

    pub fn setReg16Be(self: *MockI2cDevice, reg: u8, val: u16) void {
        if (self.word16_mode) {
            self.regs16[reg] = val;
            return;
        }
        var buf: [2]u8 = undefined;
        std.mem.writeInt(u16, &buf, val, .big);
        self.regs[reg] = buf[0];
        self.regs[reg +% 1] = buf[1];
    }

    pub fn getReg16Be(self: *const MockI2cDevice, reg: u8) u16 {
        if (self.word16_mode) return self.regs16[reg];
        return std.mem.readInt(u16, &.{ self.regs[reg], self.regs[reg +% 1] }, .big);
    }

    pub fn setReg16Le(self: *MockI2cDevice, reg: u8, val: u16) void {
        if (self.word16_mode) {
            self.regs16[reg] = val;
            return;
        }
        var buf: [2]u8 = undefined;
        std.mem.writeInt(u16, &buf, val, .little);
        self.regs[reg] = buf[0];
        self.regs[reg +% 1] = buf[1];
    }

    pub fn getReg16Le(self: *const MockI2cDevice, reg: u8) u16 {
        if (self.word16_mode) return self.regs16[reg];
        return std.mem.readInt(u16, &.{ self.regs[reg], self.regs[reg +% 1] }, .little);
    }

    pub fn setBlock(self: *MockI2cDevice, reg: u8, payload: []const u8) void {
        const n: usize = @min(payload.len, max_block_bytes);
        self.block_len[reg] = @intCast(n);
        @memcpy(self.block_data[reg][0..n], payload[0..n]);
    }

    pub fn getBlock(self: *const MockI2cDevice, reg: u8) []const u8 {
        return self.block_data[reg][0..self.block_len[reg]];
    }

    fn handleFourCcCmd(self: *MockI2cDevice, cmd: []const u8) void {
        if (cmd.len != 4) return;
        if (self.proxy_reject_cmd) {
            self.setBlock(0x08, "!CMD");
            return;
        }
        if (self.proxy_hang_cmd) return;

        const target = self.proxy_target orelse return;
        const data1 = self.getBlock(0x09);

        if (std.mem.eql(u8, cmd, "I2Cr")) {
            if (data1.len < 3) {
                self.setBlock(0x09, &.{0x02});
                self.setBlock(0x08, &.{ 0, 0, 0, 0 });
                return;
            }
            const target_addr = data1[0];
            const reg_off = data1[1];
            const read_len = data1[2];
            if (target_addr != target.addr or read_len == 0 or read_len + 1 > max_block_bytes) {
                self.setBlock(0x09, &.{0x01});
                self.setBlock(0x08, &.{ 0, 0, 0, 0 });
                return;
            }
            var resp: [max_block_bytes]u8 = @splat(0);
            resp[0] = 0x00;
            for (0..read_len) |i| {
                const idx = reg_off +% @as(u8, @intCast(i));
                resp[1 + i] = target.regs[idx];
                if (target.clear_on_read[idx]) target.regs[idx] = 0;
            }
            self.setBlock(0x09, resp[0 .. 1 + read_len]);
            self.setBlock(0x08, &.{ 0, 0, 0, 0 });
            return;
        }

        if (std.mem.eql(u8, cmd, "I2Cw")) {
            if (data1.len < 4) {
                self.setBlock(0x09, &.{0x02});
                self.setBlock(0x08, &.{ 0, 0, 0, 0 });
                return;
            }
            const target_addr = data1[0];
            const write_len = data1[1];
            if (target_addr != target.addr or write_len == 0 or data1.len < 3 + write_len) {
                self.setBlock(0x09, &.{0x01});
                self.setBlock(0x08, &.{ 0, 0, 0, 0 });
                return;
            }
            const reg_off = data1[3];
            for (data1[4 .. 3 + write_len], 0..) |byte, i| {
                target.regs[reg_off +% @as(u8, @intCast(i))] = byte;
            }
            self.setBlock(0x09, &.{0x00});
            self.setBlock(0x08, &.{ 0, 0, 0, 0 });
        }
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
    fail_addr: ?u7 = null,
    last_addr: u7 = 0,
    last_reg: u8 = 0,
    last_write_len: usize = 0,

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

    fn checkFault(self: *MockI2c, addr: u7) BusError!void {
        if (self.fail_next) |err| {
            self.fail_next = null;
            return err;
        }
        if (self.fail_addr) |fa| {
            if (fa == addr) return BusError.Nack;
        }
    }

    fn writeImpl(ctx: *anyopaque, addr: u7, data: []const u8) BusError!void {
        const self: *MockI2c = @ptrCast(@alignCast(ctx));
        self.write_count += 1;
        self.last_addr = addr;
        self.last_write_len = data.len;
        try self.checkFault(addr);

        const dev = self.getDevice(addr) orelse return BusError.Nack;
        if (data.len == 0) return BusError.InvalidLength;
        const reg = data[0];
        self.last_reg = reg;

        if (dev.block_mode) {
            if (data.len < 2) return BusError.InvalidLength;
            const len = data[1];
            if (data.len < 2 + len or len > MockI2cDevice.max_block_bytes) {
                return BusError.InvalidLength;
            }
            dev.setBlock(reg, data[2 .. 2 + len]);
            if (reg == 0x08) {
                dev.handleFourCcCmd(data[2 .. 2 + len]);
            }
            return;
        }

        if (dev.word16_mode) {
            if (data.len != 3) return BusError.InvalidLength;
            const endian: std.builtin.Endian = if (dev.word16_big_endian) .big else .little;
            dev.regs16[reg] = std.mem.readInt(u16, data[1..3], endian);
            return;
        }

        for (data[1..], 0..) |byte, i| {
            dev.regs[reg +% @as(u8, @intCast(i))] = byte;
        }
    }

    fn readImpl(ctx: *anyopaque, addr: u7, buf: []u8) BusError!void {
        const self: *MockI2c = @ptrCast(@alignCast(ctx));
        self.read_count += 1;
        self.last_addr = addr;
        try self.checkFault(addr);

        const dev = self.getDevice(addr) orelse return BusError.Nack;
        for (buf, 0..) |*slot, i| {
            slot.* = dev.regs[@as(u8, @intCast(i))];
        }
    }

    fn writeReadImpl(ctx: *anyopaque, addr: u7, write_data: []const u8, read_buf: []u8) BusError!void {
        const self: *MockI2c = @ptrCast(@alignCast(ctx));
        self.write_read_count += 1;
        self.last_addr = addr;
        try self.checkFault(addr);

        const dev = self.getDevice(addr) orelse return BusError.Nack;
        if (write_data.len == 0) return BusError.InvalidLength;
        const reg = write_data[0];
        self.last_reg = reg;

        if (dev.block_mode) {
            if (read_buf.len == 0) return BusError.InvalidLength;
            const stored_len = dev.block_len[reg];
            read_buf[0] = stored_len;
            const copy_n: usize = @min(read_buf.len - 1, stored_len);
            @memcpy(read_buf[1 .. 1 + copy_n], dev.block_data[reg][0..copy_n]);
            if (read_buf.len - 1 > copy_n) {
                @memset(read_buf[1 + copy_n ..], 0);
            }
            return;
        }

        if (dev.word16_mode) {
            if (read_buf.len != 2) return BusError.InvalidLength;
            const endian: std.builtin.Endian = if (dev.word16_big_endian) .big else .little;
            std.mem.writeInt(u16, read_buf[0..2], dev.regs16[reg], endian);
            if (dev.clear_on_read[reg]) dev.regs16[reg] = 0;
            return;
        }

        for (read_buf, 0..) |*slot, i| {
            const idx = reg +% @as(u8, @intCast(i));
            slot.* = dev.regs[idx];
            if (dev.clear_on_read[idx]) {
                dev.regs[idx] = 0;
            }
        }
    }
};

/// Deterministic mock GPIO pin tracking state and write history.
pub const MockGpio = struct {
    level: GpioLevel = .high,
    read_count: usize = 0,
    write_count: usize = 0,
    fail_next: ?GpioError = null,
    low_write_count: usize = 0,
    high_write_count: usize = 0,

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
        if (level == .low) {
            self.low_write_count += 1;
        } else {
            self.high_write_count += 1;
        }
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

test "mock i2c supports 8-bit, 16-bit, clear-on-read, and fault injection" {
    var m = MockI2c{};
    const dev = m.addDevice(0x6B);
    dev.setReg8(0x26, 0xA5);
    dev.clear_on_read[0x26] = true;

    const i2c = m.interface();
    try std.testing.expectEqual(@as(u8, 0xA5), try i2c.readReg8(0x6B, 0x26));
    try std.testing.expectEqual(@as(u8, 0x00), try i2c.readReg8(0x6B, 0x26));

    try i2c.writeReg16Be(0x6B, 0x01, 0x0348);
    try std.testing.expectEqual(@as(u16, 0x0348), try i2c.readReg16Be(0x6B, 0x01));

    m.fail_next = BusError.Timeout;
    try std.testing.expectError(BusError.Timeout, i2c.readReg8(0x6B, 0x01));
    try std.testing.expectError(BusError.Nack, i2c.readReg8(0x12, 0x00));
}

test "mock gpio and clock track state transitions accurately" {
    var pin = MockGpio{ .level = .low };
    const gpio = pin.interface();
    try std.testing.expect(try gpio.isLow());
    try gpio.write(.high);
    try std.testing.expect(try gpio.isHigh());
    try std.testing.expectEqual(@as(usize, 1), pin.high_write_count);

    var clk = MockClock{ .now_ms = 100 };
    const c = clk.interface();
    c.delayMs(25);
    try std.testing.expectEqual(@as(u64, 125), c.nowMs());
    try std.testing.expectEqual(@as(u64, 25), clk.total_delayed_ms);
}
