//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Canonical freestanding hardware bus vtable traits for `fw_drv_audio`,
//! re-exported directly from `fw_if.drv_bus` so audio IC drivers share one
//! wire-compatible bus contract with `ra8_io` / `ra8_hal` adapters and all
//! sibling `fw_drv_*` packages.

const std = @import("std");
const drv_bus = @import("fw_if").drv_bus;

pub const I2cError = drv_bus.I2cError;
pub const I2cBus = drv_bus.I2cBus;
pub const UartError = drv_bus.UartError;
pub const UartBus = drv_bus.UartBus;
pub const GpioError = drv_bus.GpioError;
pub const GpioLevel = drv_bus.GpioLevel;
pub const GpioPin = drv_bus.GpioPin;
pub const Clock = drv_bus.Clock;
pub const PowerGatedI2cBus = drv_bus.PowerGatedI2cBus;
pub const FourCcI2cProxy = drv_bus.FourCcI2cProxy;

test "I2cBus register helpers read, write, modify, and 16-bit endian round-trip" {
    const FakeI2c = struct {
        regs: [256]u8 = @splat(0),
        expected_addr: u7 = 0x48,

        fn writeFn(ctx: *anyopaque, addr: u7, data: []const u8) I2cError!void {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            if (addr != self.expected_addr) return error.Nack;
            if (data.len == 0) return error.InvalidArg;
            var reg_idx: usize = data[0];
            for (data[1..]) |byte| {
                self.regs[reg_idx & 0xFF] = byte;
                reg_idx += 1;
            }
        }

        fn readFn(ctx: *anyopaque, addr: u7, out: []u8) I2cError!void {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            if (addr != self.expected_addr) return error.Nack;
            for (out, 0..) |*slot, i| slot.* = self.regs[i & 0xFF];
        }

        fn writeReadFn(ctx: *anyopaque, addr: u7, tx: []const u8, rx: []u8) I2cError!void {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            if (addr != self.expected_addr) return error.Nack;
            if (tx.len != 1) return error.InvalidArg;
            var reg_idx: usize = tx[0];
            for (rx) |*slot| {
                slot.* = self.regs[reg_idx & 0xFF];
                reg_idx += 1;
            }
        }

        fn bus(self: *@This()) I2cBus {
            return .{
                .ctx = self,
                .vtable = &.{
                    .write = writeFn,
                    .read = readFn,
                    .writeRead = writeReadFn,
                },
            };
        }
    };

    var fake = FakeI2c{};
    const i2c = fake.bus();

    try i2c.writeReg(0x48, 0x10, 0xA5);
    try std.testing.expectEqual(@as(u8, 0xA5), try i2c.readReg(0x48, 0x10));

    const updated = try i2c.modifyReg(0x48, 0x10, 0x0F, 0x03);
    try std.testing.expectEqual(@as(u8, 0xA3), updated);
    try std.testing.expectEqual(@as(u8, 0xA3), try i2c.readReg(0x48, 0x10));

    try i2c.writeReg16Le(0x48, 0x20, 0x1234);
    try std.testing.expectEqual(@as(u8, 0x34), fake.regs[0x20]);
    try std.testing.expectEqual(@as(u8, 0x12), fake.regs[0x21]);
    try std.testing.expectEqual(@as(u16, 0x1234), try i2c.readReg16Le(0x48, 0x20));

    try i2c.writeReg16Be(0x48, 0x30, 0xABCD);
    try std.testing.expectEqual(@as(u8, 0xAB), fake.regs[0x30]);
    try std.testing.expectEqual(@as(u8, 0xCD), fake.regs[0x31]);
    try std.testing.expectEqual(@as(u16, 0xABCD), try i2c.readReg16Be(0x48, 0x30));

    try std.testing.expectError(error.Nack, i2c.readReg(0x49, 0x10));
}

test "UartBus writeAll handles chunked writes and stalled timeout" {
    const FakeUart = struct {
        buf: [32]u8 = @splat(0),
        len: usize = 0,
        chunk: usize = 2,
        stall: bool = false,

        fn writeFn(ctx: *anyopaque, data: []const u8) UartError!usize {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            if (self.stall) return 0;
            const n = @min(data.len, self.chunk);
            @memcpy(self.buf[self.len .. self.len + n], data[0..n]);
            self.len += n;
            return n;
        }

        fn readFn(_: *anyopaque, _: []u8) UartError!usize {
            return 0;
        }

        fn bus(self: *@This()) UartBus {
            return .{
                .ctx = self,
                .vtable = &.{ .write = writeFn, .read = readFn },
            };
        }
    };

    var fake = FakeUart{};
    const uart = fake.bus();
    try uart.writeAll("AT+VER\r\n");
    try std.testing.expectEqualStrings("AT+VER\r\n", fake.buf[0..fake.len]);

    fake.stall = true;
    try std.testing.expectError(error.Timeout, uart.writeAll("AT\r\n"));
}

test "GpioPin and Clock vtable helpers work cleanly" {
    const FakeGpio = struct {
        level: GpioLevel = .low,
        fail: bool = false,

        fn readFn(ctx: *anyopaque) GpioError!GpioLevel {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            if (self.fail) return error.IoError;
            return self.level;
        }

        fn writeFn(ctx: *anyopaque, level: GpioLevel) GpioError!void {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            if (self.fail) return error.IoError;
            self.level = level;
        }

        fn pin(self: *@This()) GpioPin {
            return .{ .ctx = self, .vtable = &.{ .read = readFn, .write = writeFn } };
        }
    };

    const FakeClock = struct {
        now: u64 = 100,

        fn nowFn(ctx: *anyopaque) u64 {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            return self.now;
        }

        fn delayFn(ctx: *anyopaque, ms: u32) void {
            const self: *@This() = @ptrCast(@alignCast(ctx));
            self.now += ms;
        }

        fn clock(self: *@This()) Clock {
            return .{ .ctx = self, .vtable = &.{ .nowMs = nowFn, .delayMs = delayFn } };
        }
    };

    var g = FakeGpio{};
    const pin = g.pin();
    try pin.setHigh();
    try std.testing.expect(try pin.readBool());
    try pin.setLow();
    try std.testing.expect(!(try pin.readBool()));
    g.fail = true;
    try std.testing.expectError(error.IoError, pin.setHigh());

    var c = FakeClock{};
    const clk = c.clock();
    const t0 = clk.nowMs();
    clk.delayMs(25);
    try std.testing.expectEqual(@as(u64, 25), clk.elapsedMs(t0));
}
