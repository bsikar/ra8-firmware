//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Deterministic, zero-allocation mock implementations of `I2cBus`, `GpioPin`,
//! `PwmOut`, and `Clock` with a shared chronological `EventLog` for proving
//! exact hardware power-up, power-down, `I_off`, and fault-abort sequencing.

const std = @import("std");
const bus = @import("bus.zig");

/// Maximum events stored in a single `EventLog`.
pub const max_events: usize = 512;

/// Single chronological hardware bus operation recorded by mocks.
pub const Event = union(enum) {
    gpio_write: struct { id: u8, high: bool, ts_ms: u64 },
    i2c_write: struct { addr: u7, reg: u8, val: u8, len: u8, ts_ms: u64 },
    i2c_read: struct { addr: u7, reg: ?u8, len: u8, ts_ms: u64 },
    pwm_freq: struct { id: u8, freq_hz: u32, ts_ms: u64 },
    pwm_duty: struct { id: u8, duty_bps: u16, ts_ms: u64 },
    delay: struct { ms: u32, ts_ms: u64 },
};

/// Bounded chronological log of all mock bus operations.
pub const EventLog = struct {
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

    pub fn slice(self: *const EventLog) []const Event {
        return self.items[0..self.len];
    }

    pub fn clear(self: *EventLog) void {
        self.len = 0;
        self.overflowed = false;
    }

    /// Find the first event index matching a GPIO write to `(id, high)` starting at `from`.
    pub fn findGpioWrite(self: *const EventLog, from: usize, id: u8, high: bool) ?usize {
        var i = from;
        while (i < self.len) : (i += 1) {
            switch (self.items[i]) {
                .gpio_write => |g| {
                    if (g.id == id and g.high == high) return i;
                },
                else => {},
            }
        }
        return null;
    }

    /// Find the first event index matching an I2C register write to `(addr, reg)` starting at `from`.
    pub fn findI2cWrite(self: *const EventLog, from: usize, addr: u7, reg: u8) ?usize {
        var i = from;
        while (i < self.len) : (i += 1) {
            switch (self.items[i]) {
                .i2c_write => |w| {
                    if (w.addr == addr and w.reg == reg) return i;
                },
                else => {},
            }
        }
        return null;
    }
};

/// Deterministic mock clock advancing only via `delayMs` or `advance`.
pub const MockClock = struct {
    now_ms: u64 = 0,
    log: ?*EventLog = null,

    pub fn advance(self: *MockClock, ms: u64) void {
        self.now_ms += ms;
    }

    pub fn interface(self: *MockClock) bus.Clock {
        return .{
            .ctx = self,
            .vtable = &.{
                .nowMs = nowMsImpl,
                .delayMs = delayMsImpl,
            },
        };
    }

    fn nowMsImpl(ctx: *anyopaque) u64 {
        const self: *MockClock = @ptrCast(@alignCast(ctx));
        return self.now_ms;
    }

    fn delayMsImpl(ctx: *anyopaque, ms: u32) void {
        const self: *MockClock = @ptrCast(@alignCast(ctx));
        self.now_ms += ms;
        if (self.log) |l| l.push(.{ .delay = .{ .ms = ms, .ts_ms = self.now_ms } });
    }
};

/// Deterministic mock GPIO pin supporting input read sequences and fault injection.
pub const MockGpio = struct {
    id: u8 = 0,
    state: bool = false,
    fail_write: ?bus.GpioError = null,
    fail_read: ?bus.GpioError = null,
    log: ?*EventLog = null,
    clock: ?*const MockClock = null,
    read_seq: [16]bool = @splat(false),
    read_seq_len: usize = 0,
    read_seq_idx: usize = 0,
    write_count: usize = 0,

    pub fn setReadSequence(self: *MockGpio, seq: []const bool) void {
        const n = @min(seq.len, self.read_seq.len);
        @memcpy(self.read_seq[0..n], seq[0..n]);
        self.read_seq_len = n;
        self.read_seq_idx = 0;
    }

    pub fn interface(self: *MockGpio) bus.GpioPin {
        return .{
            .ctx = self,
            .vtable = &.{
                .write = writeImpl,
                .read = readImpl,
            },
        };
    }

    fn writeImpl(ctx: *anyopaque, level: bus.GpioLevel) bus.GpioError!void {
        const high = level == .high;
        const self: *MockGpio = @ptrCast(@alignCast(ctx));
        if (self.fail_write) |err| return err;
        self.state = high;
        self.write_count += 1;
        const ts = if (self.clock) |c| c.now_ms else 0;
        if (self.log) |l| l.push(.{ .gpio_write = .{ .id = self.id, .high = high, .ts_ms = ts } });
    }

    fn readImpl(ctx: *anyopaque) bus.GpioError!bus.GpioLevel {
        const self: *MockGpio = @ptrCast(@alignCast(ctx));
        if (self.fail_read) |err| return err;
        if (self.read_seq_idx < self.read_seq_len) {
            const v = self.read_seq[self.read_seq_idx];
            self.read_seq_idx += 1;
            self.state = v;
            return bus.GpioLevel.fromBool(v);
        }
        return bus.GpioLevel.fromBool(self.state);
    }
};

/// Deterministic mock PWM channel tracking frequency and basis-point duty cycle.
pub const MockPwm = struct {
    id: u8 = 0,
    freq_hz: u32 = 0,
    duty_bps: u16 = 0,
    fail_freq: ?bus.PwmError = null,
    fail_duty: ?bus.PwmError = null,
    log: ?*EventLog = null,
    clock: ?*const MockClock = null,
    duty_updates: usize = 0,

    pub fn interface(self: *MockPwm) bus.PwmOut {
        return .{
            .ctx = self,
            .vtable = &.{
                .setFrequencyHz = setFreqImpl,
                .setDutyBps = setDutyImpl,
            },
        };
    }

    fn setFreqImpl(ctx: *anyopaque, freq_hz: u32) bus.PwmError!void {
        const self: *MockPwm = @ptrCast(@alignCast(ctx));
        if (self.fail_freq) |err| return err;
        self.freq_hz = freq_hz;
        const ts = if (self.clock) |c| c.now_ms else 0;
        if (self.log) |l| l.push(.{ .pwm_freq = .{ .id = self.id, .freq_hz = freq_hz, .ts_ms = ts } });
    }

    fn setDutyImpl(ctx: *anyopaque, duty_bps: u16) bus.PwmError!void {
        const self: *MockPwm = @ptrCast(@alignCast(ctx));
        if (self.fail_duty) |err| return err;
        self.duty_bps = duty_bps;
        self.duty_updates += 1;
        const ts = if (self.clock) |c| c.now_ms else 0;
        if (self.log) |l| l.push(.{ .pwm_duty = .{ .id = self.id, .duty_bps = duty_bps, .ts_ms = ts } });
    }
};

/// Queued raw I2C read packet (used for HID-over-I2C devices like TT21100).
pub const RawPacket = struct {
    data: [128]u8 = @splat(0),
    len: usize = 0,
};

/// Emulated 7-bit I2C target slot on a `MockI2c` bus.
pub const I2cDevice = struct {
    present: bool = false,
    addr: u7 = 0,
    regs: [256]u8 = @splat(0),
    /// Bits set in `read_clear_mask[reg]` are cleared after reading `reg`.
    read_clear_mask: [256]u8 = @splat(0),
    /// Optional power-isolator gate GPIO (e.g. `TP_PWR_EN` -> `PCA9306`).
    /// When non-null and LOW, any I2C transfer to this address fails with `BusDisabled`.
    power_gate: ?*const MockGpio = null,
    /// Optional callback fired on register write `(dev, reg, val)`.
    on_write: ?*const fn (dev: *I2cDevice, reg: u8, val: u8) void = null,
    /// Optional callback fired before register read `(dev, reg)`.
    on_read: ?*const fn (dev: *I2cDevice, reg: u8) void = null,
    /// Optional FIFO of raw read packets for stream/HID devices.
    rx_queue: [8]RawPacket = @splat(.{}),
    rx_head: usize = 0,
    rx_count: usize = 0,
    /// Optional GPIO (e.g. active-low `INT_N`) deasserted when `rx_queue` empties.
    int_n_pin: ?*MockGpio = null,

    pub fn enqueuePacket(self: *I2cDevice, pkt: []const u8) void {
        if (self.rx_count >= self.rx_queue.len) return;
        const idx = (self.rx_head + self.rx_count) % self.rx_queue.len;
        const n = @min(pkt.len, self.rx_queue[idx].data.len);
        @memcpy(self.rx_queue[idx].data[0..n], pkt[0..n]);
        self.rx_queue[idx].len = n;
        self.rx_count += 1;
        if (self.int_n_pin) |pin| pin.state = false;
    }

    pub fn popPacket(self: *I2cDevice) ?RawPacket {
        if (self.rx_count == 0) return null;
        const pkt = self.rx_queue[self.rx_head];
        self.rx_head = (self.rx_head + 1) % self.rx_queue.len;
        self.rx_count -= 1;
        if (self.int_n_pin) |pin| {
            pin.state = (self.rx_count == 0);
        }
        return pkt;
    }
};

/// Multi-device deterministic mock I2C bus with register files and fault injection.
pub const MockI2c = struct {
    devices: [8]I2cDevice = @splat(.{}),
    log: ?*EventLog = null,
    clock: ?*const MockClock = null,
    fail_next: ?bus.I2cError = null,
    fail_all: ?bus.I2cError = null,
    tx_count: usize = 0,

    pub fn addDevice(self: *MockI2c, addr: u7) *I2cDevice {
        for (&self.devices) |*dev| {
            if (dev.present and dev.addr == addr) return dev;
        }
        for (&self.devices) |*dev| {
            if (!dev.present) {
                dev.* = .{ .present = true, .addr = addr };
                return dev;
            }
        }
        unreachable;
    }

    pub fn findDevice(self: *MockI2c, addr: u7) ?*I2cDevice {
        for (&self.devices) |*dev| {
            if (dev.present and dev.addr == addr) return dev;
        }
        return null;
    }

    pub fn interface(self: *MockI2c) bus.I2cBus {
        return .{
            .ctx = self,
            .vtable = &.{
                .write = writeImpl,
                .read = readImpl,
                .writeRead = writeReadImpl,
            },
        };
    }

    fn checkFault(self: *MockI2c) bus.I2cError!void {
        if (self.fail_all) |err| return err;
        if (self.fail_next) |err| {
            self.fail_next = null;
            return err;
        }
    }

    fn resolveTarget(self: *MockI2c, addr: u7) bus.I2cError!*I2cDevice {
        const dev = self.findDevice(addr) orelse return error.Nack;
        if (dev.power_gate) |gate| {
            if (!gate.state) return error.BusDisabled;
        }
        return dev;
    }

    fn writeImpl(ctx: *anyopaque, addr: u7, data: []const u8) bus.I2cError!void {
        const self: *MockI2c = @ptrCast(@alignCast(ctx));
        try self.checkFault();
        const dev = try self.resolveTarget(addr);
        self.tx_count += 1;

        const reg = data[0];
        const first_val: u8 = if (data.len >= 2) data[1] else 0;
        if (data.len >= 2) {
            var i: usize = 1;
            while (i < data.len) : (i += 1) {
                const r: u8 = reg +% @as(u8, @intCast(i - 1));
                dev.regs[r] = data[i];
                if (dev.on_write) |cb| cb(dev, r, data[i]);
            }
        }

        const ts = if (self.clock) |c| c.now_ms else 0;
        if (self.log) |l| l.push(.{ .i2c_write = .{
            .addr = addr,
            .reg = reg,
            .val = first_val,
            .len = @intCast(@min(data.len, 255)),
            .ts_ms = ts,
        } });
    }

    fn readImpl(ctx: *anyopaque, addr: u7, buf: []u8) bus.I2cError!void {
        const self: *MockI2c = @ptrCast(@alignCast(ctx));
        try self.checkFault();
        const dev = try self.resolveTarget(addr);
        self.tx_count += 1;

        if (dev.popPacket()) |pkt| {
            @memset(buf, 0);
            const n = @min(buf.len, pkt.len);
            @memcpy(buf[0..n], pkt.data[0..n]);
        } else {
            @memset(buf, 0);
        }

        const ts = if (self.clock) |c| c.now_ms else 0;
        if (self.log) |l| l.push(.{ .i2c_read = .{
            .addr = addr,
            .reg = null,
            .len = @intCast(@min(buf.len, 255)),
            .ts_ms = ts,
        } });
    }

    fn writeReadImpl(ctx: *anyopaque, addr: u7, tx: []const u8, rx: []u8) bus.I2cError!void {
        const self: *MockI2c = @ptrCast(@alignCast(ctx));
        try self.checkFault();
        const dev = try self.resolveTarget(addr);
        self.tx_count += 1;

        const start_reg = tx[0];
        for (rx, 0..) |*slot, idx| {
            const r: u8 = start_reg +% @as(u8, @intCast(idx));
            if (dev.on_read) |cb| cb(dev, r);
            slot.* = dev.regs[r];
            dev.regs[r] &= ~dev.read_clear_mask[r];
        }

        const ts = if (self.clock) |c| c.now_ms else 0;
        if (self.log) |l| l.push(.{ .i2c_read = .{
            .addr = addr,
            .reg = start_reg,
            .len = @intCast(@min(rx.len, 255)),
            .ts_ms = ts,
        } });
    }
};

test "mock I2C enforces power-gate isolation and read-to-clear registers" {
    var log = EventLog{};
    var clk = MockClock{ .log = &log };
    var pwr_en = MockGpio{ .id = 1, .state = false, .log = &log, .clock = &clk };
    var i2c_mock = MockI2c{ .log = &log, .clock = &clk };
    const dev = i2c_mock.addDevice(0x68);
    dev.power_gate = &pwr_en;
    dev.regs[0x07] = 0xAA;
    dev.read_clear_mask[0x07] = 0xFF;

    const i2c = i2c_mock.interface();
    try std.testing.expectError(error.BusDisabled, i2c.readReg(0x68, 0x07));

    try pwr_en.interface().setHigh();
    try std.testing.expectEqual(@as(u8, 0xAA), try i2c.readReg(0x68, 0x07));
    try std.testing.expectEqual(@as(u8, 0x00), try i2c.readReg(0x68, 0x07));
    try std.testing.expectError(error.Nack, i2c.readReg(0x55, 0x00));
}
