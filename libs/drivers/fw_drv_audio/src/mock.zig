//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Freestanding-compatible zero-heap mock bus fixtures (`MockClock`,
//! `MockGpioPin`, `MockI2cBus`, `MockUartBus`, `EventLog`) for deterministic
//! host unit tests and downstream board/daemon integration tests.

const std = @import("std");
const bus = @import("bus.zig");

pub const EventKind = enum(u8) {
    delay_ms,
    gpio_write,
    i2c_write,
    i2c_read,
    soft_mute,
};

pub const Event = struct {
    time_ms: u64,
    kind: EventKind,
    id: u8,
    value: u32,
};

pub const EventLog = struct {
    pub const max_events: usize = 256;

    items: [max_events]Event = undefined,
    len: usize = 0,
    overflowed: bool = false,

    pub fn push(self: *EventLog, ev: Event) void {
        if (self.len < max_events) {
            self.items[self.len] = ev;
            self.len += 1;
        } else {
            self.overflowed = true;
        }
    }

    pub fn clear(self: *EventLog) void {
        self.len = 0;
        self.overflowed = false;
    }

    pub fn slice(self: *const EventLog) []const Event {
        return self.items[0..self.len];
    }
};

pub const MockClock = struct {
    now_ms: u64 = 0,
    total_delay_ms: u64 = 0,
    delay_calls: usize = 0,
    auto_step_on_now_ms: u32 = 0,
    log: ?*EventLog = null,

    pub fn clock(self: *MockClock) bus.Clock {
        return .{
            .ctx = self,
            .vtable = &.{
                .nowMs = nowMsFn,
                .delayMs = delayMsFn,
            },
        };
    }

    fn nowMsFn(ptr: *anyopaque) u64 {
        const self: *MockClock = @ptrCast(@alignCast(ptr));
        const current = self.now_ms;
        self.now_ms += self.auto_step_on_now_ms;
        return current;
    }

    fn delayMsFn(ptr: *anyopaque, ms: u32) void {
        const self: *MockClock = @ptrCast(@alignCast(ptr));
        if (self.log) |l| {
            l.push(.{ .time_ms = self.now_ms, .kind = .delay_ms, .id = 0, .value = ms });
        }
        self.now_ms += ms;
        self.total_delay_ms += ms;
        self.delay_calls += 1;
    }
};

pub const MockGpioPin = struct {
    id: u8 = 0,
    level: bool = false,
    write_count: usize = 0,
    read_count: usize = 0,
    fail_write_after: ?usize = null,
    fail_read_after: ?usize = null,
    clock: ?*MockClock = null,
    log: ?*EventLog = null,

    pub fn pin(self: *MockGpioPin) bus.GpioPin {
        return .{
            .ctx = self,
            .vtable = &.{
                .read = readFn,
                .write = writeFn,
            },
        };
    }

    fn readFn(ptr: *anyopaque) bus.GpioError!bus.GpioLevel {
        const self: *MockGpioPin = @ptrCast(@alignCast(ptr));
        if (self.fail_read_after) |limit| {
            if (self.read_count >= limit) return error.IoError;
        }
        self.read_count += 1;
        return bus.GpioLevel.fromBool(self.level);
    }

    fn writeFn(ptr: *anyopaque, level: bus.GpioLevel) bus.GpioError!void {
        const high = level == .high;
        const self: *MockGpioPin = @ptrCast(@alignCast(ptr));
        if (self.fail_write_after) |limit| {
            if (self.write_count >= limit) return error.IoError;
        }
        self.write_count += 1;
        self.level = high;
        if (self.log) |l| {
            const t = if (self.clock) |c| c.now_ms else 0;
            l.push(.{ .time_ms = t, .kind = .gpio_write, .id = self.id, .value = if (high) 1 else 0 });
        }
    }
};

pub const MockI2cBus = struct {
    pub const max_devices: usize = 8;

    pub const Device = struct {
        addr: u7 = 0,
        present: bool = false,
        regs: [256]u8 = @splat(0),
        on_write: ?*const fn (dev: *Device, reg: u8, val: u8) void = null,
        on_read: ?*const fn (dev: *Device, reg: u8) void = null,
    };

    devices: [max_devices]Device = @splat(.{}),
    op_count: usize = 0,
    write_count: usize = 0,
    read_count: usize = 0,
    fail_after_ops: ?usize = null,
    fail_err: bus.I2cError = error.Nack,
    nack_reg: ?struct { addr: u7, reg: u8 } = null,
    clock: ?*MockClock = null,
    log: ?*EventLog = null,

    pub fn addDevice(self: *MockI2cBus, addr: u7) ?*Device {
        for (&self.devices) |*d| {
            if (d.present and d.addr == addr) return d;
        }
        for (&self.devices) |*d| {
            if (!d.present) {
                d.* = .{ .addr = addr, .present = true };
                return d;
            }
        }
        return null;
    }

    pub fn findDevice(self: *MockI2cBus, addr: u7) ?*Device {
        for (&self.devices) |*d| {
            if (d.present and d.addr == addr) return d;
        }
        return null;
    }

    pub fn i2cBus(self: *MockI2cBus) bus.I2cBus {
        return .{
            .ctx = self,
            .vtable = &.{
                .write = writeFn,
                .read = readFn,
                .writeRead = writeReadFn,
            },
        };
    }

    fn checkInjectedError(self: *MockI2cBus) bus.I2cError!void {
        if (self.fail_after_ops) |limit| {
            if (self.op_count >= limit) return self.fail_err;
        }
        self.op_count += 1;
    }

    fn writeFn(ptr: *anyopaque, addr: u7, data: []const u8) bus.I2cError!void {
        const self: *MockI2cBus = @ptrCast(@alignCast(ptr));
        try self.checkInjectedError();
        if (data.len == 0) return error.InvalidArg;
        const dev = self.findDevice(addr) orelse return error.Nack;
        if (self.nack_reg) |nr| {
            if (nr.addr == addr and nr.reg == data[0]) return error.Nack;
        }
        self.write_count += 1;
        var reg_idx: usize = data[0];
        for (data[1..]) |val| {
            const r: u8 = @truncate(reg_idx);
            dev.regs[r] = val;
            if (dev.on_write) |cb| cb(dev, r, val);
            if (self.log) |l| {
                const t = if (self.clock) |c| c.now_ms else 0;
                l.push(.{ .time_ms = t, .kind = .i2c_write, .id = r, .value = val });
            }
            reg_idx += 1;
        }
    }

    fn readFn(ptr: *anyopaque, addr: u7, out: []u8) bus.I2cError!void {
        const self: *MockI2cBus = @ptrCast(@alignCast(ptr));
        try self.checkInjectedError();
        const dev = self.findDevice(addr) orelse return error.Nack;
        self.read_count += 1;
        for (out, 0..) |*slot, i| {
            const r: u8 = @truncate(i);
            slot.* = dev.regs[r];
            if (dev.on_read) |cb| cb(dev, r);
        }
    }

    fn writeReadFn(ptr: *anyopaque, addr: u7, tx: []const u8, rx: []u8) bus.I2cError!void {
        const self: *MockI2cBus = @ptrCast(@alignCast(ptr));
        try self.checkInjectedError();
        if (tx.len != 1) return error.InvalidArg;
        const dev = self.findDevice(addr) orelse return error.Nack;
        if (self.nack_reg) |nr| {
            if (nr.addr == addr and nr.reg == tx[0]) return error.Nack;
        }
        self.read_count += 1;
        var reg_idx: usize = tx[0];
        for (rx) |*slot| {
            const r: u8 = @truncate(reg_idx);
            slot.* = dev.regs[r];
            if (dev.on_read) |cb| cb(dev, r);
            if (self.log) |l| {
                const t = if (self.clock) |c| c.now_ms else 0;
                l.push(.{ .time_ms = t, .kind = .i2c_read, .id = r, .value = slot.* });
            }
            reg_idx += 1;
        }
    }
};

pub const MockUartBus = struct {
    pub const buf_cap: usize = 1024;

    tx_buf: [buf_cap]u8 = @splat(0),
    tx_len: usize = 0,
    rx_buf: [buf_cap]u8 = @splat(0),
    rx_head: usize = 0,
    rx_tail: usize = 0,
    max_read_chunk: usize = buf_cap,
    max_write_chunk: usize = buf_cap,
    fail_write_err: ?bus.UartError = null,
    fail_read_err: ?bus.UartError = null,
    stall_writes: bool = false,

    pub fn uartBus(self: *MockUartBus) bus.UartBus {
        return .{
            .ctx = self,
            .vtable = &.{
                .write = writeFn,
                .read = readFn,
            },
        };
    }

    pub fn pushRx(self: *MockUartBus, data: []const u8) bool {
        if (self.rx_tail + data.len > buf_cap) {
            self.compactRx();
            if (self.rx_tail + data.len > buf_cap) return false;
        }
        @memcpy(self.rx_buf[self.rx_tail .. self.rx_tail + data.len], data);
        self.rx_tail += data.len;
        return true;
    }

    pub fn txSlice(self: *const MockUartBus) []const u8 {
        return self.tx_buf[0..self.tx_len];
    }

    pub fn clearTx(self: *MockUartBus) void {
        self.tx_len = 0;
    }

    fn compactRx(self: *MockUartBus) void {
        const rem = self.rx_tail - self.rx_head;
        if (rem > 0 and self.rx_head > 0) {
            std.mem.copyForwards(u8, self.rx_buf[0..rem], self.rx_buf[self.rx_head..self.rx_tail]);
        }
        self.rx_head = 0;
        self.rx_tail = rem;
    }

    fn writeFn(ptr: *anyopaque, data: []const u8) bus.UartError!usize {
        const self: *MockUartBus = @ptrCast(@alignCast(ptr));
        if (self.fail_write_err) |e| return e;
        if (self.stall_writes) return 0;
        const avail = buf_cap - self.tx_len;
        if (avail == 0) return error.Overrun;
        const n = @min(@min(data.len, self.max_write_chunk), avail);
        @memcpy(self.tx_buf[self.tx_len .. self.tx_len + n], data[0..n]);
        self.tx_len += n;
        return n;
    }

    fn readFn(ptr: *anyopaque, out: []u8) bus.UartError!usize {
        const self: *MockUartBus = @ptrCast(@alignCast(ptr));
        if (self.fail_read_err) |e| return e;
        const rem = self.rx_tail - self.rx_head;
        if (rem == 0) return 0;
        const n = @min(@min(out.len, self.max_read_chunk), rem);
        @memcpy(out[0..n], self.rx_buf[self.rx_head .. self.rx_head + n]);
        self.rx_head += n;
        if (self.rx_head == self.rx_tail) {
            self.rx_head = 0;
            self.rx_tail = 0;
        }
        return n;
    }
};

test "MockClock, MockGpioPin, and EventLog record ordered transitions" {
    var log = EventLog{};
    var clk = MockClock{ .log = &log };
    var pin = MockGpioPin{ .id = 7, .clock = &clk, .log = &log };

    try pin.pin().setHigh();
    clk.clock().delayMs(25);
    try pin.pin().setLow();

    try std.testing.expectEqual(@as(u64, 25), clk.now_ms);
    try std.testing.expectEqual(@as(usize, 3), log.slice().len);
    try std.testing.expectEqual(EventKind.gpio_write, log.items[0].kind);
    try std.testing.expectEqual(@as(u32, 1), log.items[0].value);
    try std.testing.expectEqual(EventKind.delay_ms, log.items[1].kind);
    try std.testing.expectEqual(@as(u32, 25), log.items[1].value);
    try std.testing.expectEqual(EventKind.gpio_write, log.items[2].kind);
    try std.testing.expectEqual(@as(u32, 0), log.items[2].value);
    try std.testing.expectEqual(@as(u64, 25), log.items[2].time_ms);
}

test "MockI2cBus supports device isolation and error injection" {
    var i2c = MockI2cBus{};
    const dev = i2c.addDevice(0x48).?;
    dev.regs[0xE1] = 0x39;

    try std.testing.expectEqual(@as(u8, 0x39), try i2c.i2cBus().readReg(0x48, 0xE1));
    try std.testing.expectError(error.Nack, i2c.i2cBus().readReg(0x4E, 0x00));

    i2c.fail_after_ops = i2c.op_count;
    i2c.fail_err = error.BusError;
    try std.testing.expectError(error.BusError, i2c.i2cBus().writeReg(0x48, 0x00, 0x01));
}

test "MockUartBus supports chunked RX and TX capture" {
    var uart = MockUartBus{ .max_read_chunk = 2 };
    try std.testing.expect(uart.pushRx("OK\r\n"));
    try uart.uartBus().writeAll("AT\r\n");
    try std.testing.expectEqualStrings("AT\r\n", uart.txSlice());

    var buf: [8]u8 = undefined;
    const n1 = try uart.uartBus().read(&buf);
    try std.testing.expectEqual(@as(usize, 2), n1);
    try std.testing.expectEqualStrings("OK", buf[0..n1]);
    const n2 = try uart.uartBus().read(&buf);
    try std.testing.expectEqual(@as(usize, 2), n2);
    try std.testing.expectEqualStrings("\r\n", buf[0..n2]);
    try std.testing.expectEqual(@as(usize, 0), try uart.uartBus().read(&buf));
}
