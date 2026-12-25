//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-dependency freestanding-safe hardware bus vtable traits for audio IC
//! drivers (`I2cBus`, `UartBus`, `GpioPin`, `Clock`).

const std = @import("std");

pub const I2cError = error{
    Nack,
    ArbitrationLost,
    BusError,
    Timeout,
    InvalidArg,
};

pub const I2cBus = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        write: *const fn (ptr: *anyopaque, addr: u7, data: []const u8) I2cError!void,
        read: *const fn (ptr: *anyopaque, addr: u7, out: []u8) I2cError!void,
        writeRead: *const fn (ptr: *anyopaque, addr: u7, tx: []const u8, rx: []u8) I2cError!void,
    };

    pub fn write(self: I2cBus, addr: u7, data: []const u8) I2cError!void {
        return self.vtable.write(self.ptr, addr, data);
    }

    pub fn read(self: I2cBus, addr: u7, out: []u8) I2cError!void {
        return self.vtable.read(self.ptr, addr, out);
    }

    pub fn writeRead(self: I2cBus, addr: u7, tx: []const u8, rx: []u8) I2cError!void {
        return self.vtable.writeRead(self.ptr, addr, tx, rx);
    }

    pub fn writeReg(self: I2cBus, addr: u7, reg: u8, value: u8) I2cError!void {
        const buf = [_]u8{ reg, value };
        return self.write(addr, &buf);
    }

    pub fn readReg(self: I2cBus, addr: u7, reg: u8) I2cError!u8 {
        const tx = [_]u8{reg};
        var rx = [_]u8{0};
        try self.writeRead(addr, &tx, &rx);
        return rx[0];
    }

    pub fn writeReg16Le(self: I2cBus, addr: u7, reg: u8, value: u16) I2cError!void {
        const buf = [_]u8{
            reg,
            @as(u8, @truncate(value)),
            @as(u8, @truncate(value >> 8)),
        };
        return self.write(addr, &buf);
    }

    pub fn readReg16Le(self: I2cBus, addr: u7, reg: u8) I2cError!u16 {
        const tx = [_]u8{reg};
        var rx = [_]u8{ 0, 0 };
        try self.writeRead(addr, &tx, &rx);
        return @as(u16, rx[0]) | (@as(u16, rx[1]) << 8);
    }

    pub fn writeReg16Be(self: I2cBus, addr: u7, reg: u8, value: u16) I2cError!void {
        const buf = [_]u8{
            reg,
            @as(u8, @truncate(value >> 8)),
            @as(u8, @truncate(value)),
        };
        return self.write(addr, &buf);
    }

    pub fn readReg16Be(self: I2cBus, addr: u7, reg: u8) I2cError!u16 {
        const tx = [_]u8{reg};
        var rx = [_]u8{ 0, 0 };
        try self.writeRead(addr, &tx, &rx);
        return (@as(u16, rx[0]) << 8) | @as(u16, rx[1]);
    }

    pub fn modifyReg(self: I2cBus, addr: u7, reg: u8, mask: u8, set_bits: u8) I2cError!u8 {
        const current = try self.readReg(addr, reg);
        const updated = (current & ~mask) | (set_bits & mask);
        try self.writeReg(addr, reg, updated);
        return updated;
    }
};

pub const UartError = error{
    Timeout,
    Overrun,
    Framing,
    Parity,
    Busy,
    Disconnected,
};

pub const UartBus = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        write: *const fn (ptr: *anyopaque, data: []const u8) UartError!usize,
        read: *const fn (ptr: *anyopaque, out: []u8) UartError!usize,
    };

    pub fn write(self: UartBus, data: []const u8) UartError!usize {
        return self.vtable.write(self.ptr, data);
    }

    pub fn read(self: UartBus, out: []u8) UartError!usize {
        return self.vtable.read(self.ptr, out);
    }

    /// Writes all bytes in `data` with a bounded zero-progress retry cap so a
    /// stalled UART backend returns `error.Timeout` instead of spinning forever.
    pub fn writeAll(self: UartBus, data: []const u8) UartError!void {
        const max_zero_progress_spins: usize = 64;
        var offset: usize = 0;
        var zero_spins: usize = 0;
        while (offset < data.len) {
            const written = try self.write(data[offset..]);
            if (written == 0) {
                zero_spins += 1;
                if (zero_spins >= max_zero_progress_spins) return error.Timeout;
                continue;
            }
            if (written > data.len - offset) return error.Overrun;
            offset += written;
            zero_spins = 0;
        }
    }
};

pub const GpioError = error{
    IoError,
};

pub const GpioPin = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        read: *const fn (ptr: *anyopaque) GpioError!bool,
        write: *const fn (ptr: *anyopaque, high: bool) GpioError!void,
    };

    pub fn read(self: GpioPin) GpioError!bool {
        return self.vtable.read(self.ptr);
    }

    pub fn write(self: GpioPin, high: bool) GpioError!void {
        return self.vtable.write(self.ptr, high);
    }

    pub fn setHigh(self: GpioPin) GpioError!void {
        return self.write(true);
    }

    pub fn setLow(self: GpioPin) GpioError!void {
        return self.write(false);
    }
};

pub const Clock = struct {
    ptr: *anyopaque,
    vtable: *const VTable,

    pub const VTable = struct {
        nowMs: *const fn (ptr: *anyopaque) u64,
        delayMs: *const fn (ptr: *anyopaque, ms: u32) void,
    };

    pub fn nowMs(self: Clock) u64 {
        return self.vtable.nowMs(self.ptr);
    }

    pub fn delayMs(self: Clock, ms: u32) void {
        self.vtable.delayMs(self.ptr, ms);
    }

    pub fn elapsedMs(self: Clock, start_ms: u64) u64 {
        return self.nowMs() -% start_ms;
    }
};

test "I2cBus register helpers read, write, modify, and 16-bit endian round-trip" {
    const FakeI2c = struct {
        regs: [256]u8 = @splat(0),
        expected_addr: u7 = 0x48,

        fn writeFn(ptr: *anyopaque, addr: u7, data: []const u8) I2cError!void {
            const self: *@This() = @ptrCast(@alignCast(ptr));
            if (addr != self.expected_addr) return error.Nack;
            if (data.len == 0) return error.InvalidArg;
            var reg_idx: usize = data[0];
            for (data[1..]) |byte| {
                self.regs[reg_idx & 0xFF] = byte;
                reg_idx += 1;
            }
        }

        fn readFn(ptr: *anyopaque, addr: u7, out: []u8) I2cError!void {
            const self: *@This() = @ptrCast(@alignCast(ptr));
            if (addr != self.expected_addr) return error.Nack;
            for (out, 0..) |*slot, i| slot.* = self.regs[i & 0xFF];
        }

        fn writeReadFn(ptr: *anyopaque, addr: u7, tx: []const u8, rx: []u8) I2cError!void {
            const self: *@This() = @ptrCast(@alignCast(ptr));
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
                .ptr = self,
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

        fn writeFn(ptr: *anyopaque, data: []const u8) UartError!usize {
            const self: *@This() = @ptrCast(@alignCast(ptr));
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
                .ptr = self,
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
        level: bool = false,
        fail: bool = false,

        fn readFn(ptr: *anyopaque) GpioError!bool {
            const self: *@This() = @ptrCast(@alignCast(ptr));
            if (self.fail) return error.IoError;
            return self.level;
        }

        fn writeFn(ptr: *anyopaque, high: bool) GpioError!void {
            const self: *@This() = @ptrCast(@alignCast(ptr));
            if (self.fail) return error.IoError;
            self.level = high;
        }

        fn pin(self: *@This()) GpioPin {
            return .{ .ptr = self, .vtable = &.{ .read = readFn, .write = writeFn } };
        }
    };

    const FakeClock = struct {
        now: u64 = 100,

        fn nowFn(ptr: *anyopaque) u64 {
            const self: *@This() = @ptrCast(@alignCast(ptr));
            return self.now;
        }

        fn delayFn(ptr: *anyopaque, ms: u32) void {
            const self: *@This() = @ptrCast(@alignCast(ptr));
            self.now += ms;
        }

        fn clock(self: *@This()) Clock {
            return .{ .ptr = self, .vtable = &.{ .nowMs = nowFn, .delayMs = delayFn } };
        }
    };

    var g = FakeGpio{};
    const pin = g.pin();
    try pin.setHigh();
    try std.testing.expect(try pin.read());
    try pin.setLow();
    try std.testing.expect(!(try pin.read()));
    g.fail = true;
    try std.testing.expectError(error.IoError, pin.setHigh());

    var c = FakeClock{};
    const clk = c.clock();
    const t0 = clk.nowMs();
    clk.delayMs(25);
    try std.testing.expectEqual(@as(u64, 25), clk.elapsedMs(t0));
}
