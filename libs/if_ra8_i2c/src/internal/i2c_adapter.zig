//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure configuration translation, state tracking, and HAL dispatch for the
//! RA8 IIC (RIIC) controller adapter.

const std = @import("std");
const Err = @import("err").Err;

pub const channel_count: u8 = 3;
pub const clock_id_pclkb: u8 = 4;
pub const max_addr_7bit: u8 = 0x7F;

pub const Speed = struct {
    pub const none: u8 = 0;
    pub const std: u8 = 1;
    pub const fast: u8 = 2;
    pub const fast_plus: u8 = 3;
};

pub const BusHz = struct {
    pub const std: u32 = 100_000;
    pub const fast: u32 = 400_000;
    pub const fast_plus: u32 = 1_000_000;
};

/// `fw_i2c_config_t`.
pub const Config = extern struct {
    speed: u8,
};

/// `ra8_i2c_cfg_t`.
pub const HalConfig = extern struct {
    bus_hz: u32,
    pclkb_hz: u32,
};

comptime {
    std.debug.assert(@sizeOf(Config) == 1);
    std.debug.assert(@sizeOf(HalConfig) == 8);
}

pub fn translateSpeed(speed: u8) ?u32 {
    return switch (speed) {
        Speed.std => BusHz.std,
        Speed.fast => BusHz.fast,
        Speed.fast_plus => BusHz.fast_plus,
        else => null,
    };
}

pub const State = struct {
    open: [channel_count]bool = @splat(false),

    pub fn configure(self: *State, ops: anytype, bus: u8, cfg: Config) u16 {
        if (bus >= channel_count) return Err.not_found;
        const bus_hz = translateSpeed(cfg.speed) orelse return Err.invalid_arg;

        var pclkb_hz: u32 = 0;
        const clk_err = ops.getClockHz(clock_id_pclkb, &pclkb_hz);
        if (clk_err != Err.ok) return clk_err;
        if (pclkb_hz == 0) return Err.invalid_arg;

        if (self.open[bus]) {
            const deinit_err = ops.deinit(bus);
            if (deinit_err != Err.ok) return deinit_err;
            self.open[bus] = false;
        }

        const hal_cfg: HalConfig = .{ .bus_hz = bus_hz, .pclkb_hz = pclkb_hz };
        const init_err = ops.init(bus, &hal_cfg);
        if (init_err != Err.ok) return init_err;

        self.open[bus] = true;
        return Err.ok;
    }

    pub fn write(
        self: *const State,
        ops: anytype,
        bus: u8,
        target: u8,
        bytes: ?[*]const u8,
        len: usize,
    ) u16 {
        if (bus >= channel_count) return Err.not_found;
        if (target > max_addr_7bit) return Err.invalid_arg;
        if (!self.open[bus]) return Err.invalid_state;
        if (len == 0) return Err.ok;
        const buf = bytes orelse return Err.invalid_arg;
        if (len > std.math.maxInt(u32)) return Err.invalid_size;
        return ops.write(bus, target, buf, @intCast(len), true);
    }

    pub fn read(
        self: *const State,
        ops: anytype,
        bus: u8,
        target: u8,
        out: ?[*]u8,
        len: usize,
    ) u16 {
        if (bus >= channel_count) return Err.not_found;
        if (target > max_addr_7bit) return Err.invalid_arg;
        if (!self.open[bus]) return Err.invalid_state;
        if (len == 0) return Err.ok;
        const buf = out orelse return Err.invalid_arg;
        if (len > std.math.maxInt(u32)) return Err.invalid_size;
        return ops.read(bus, target, buf, @intCast(len));
    }

    pub fn close(self: *State, ops: anytype, bus: u8) u16 {
        if (bus >= channel_count) return Err.not_found;
        if (!self.open[bus]) return Err.invalid_state;

        const rc = ops.deinit(bus);
        if (rc != Err.ok) return rc;
        self.open[bus] = false;
        return Err.ok;
    }
};

// --- tests ---

const i2c = @This();

const FakeHal = struct {
    pclkb_hz: u32 = 62_500_000,
    clk_rc: u16 = Err.ok,
    init_rc: u16 = Err.ok,
    deinit_rc: u16 = Err.ok,
    write_rc: u16 = Err.ok,
    read_rc: u16 = Err.ok,

    inits: u32 = 0,
    deinits: u32 = 0,
    last_bus: u8 = 0xFF,
    last_target: u8 = 0xFF,
    last_send_stop: bool = false,
    last_cfg: i2c.HalConfig = .{ .bus_hz = 0, .pclkb_hz = 0 },

    tx_buf: [64]u8 = @splat(0),
    tx_len: usize = 0,
    rx_fill: u8 = 0x42,

    pub fn getClockHz(self: *FakeHal, id: u8, out_hz: *u32) u16 {
        if (self.clk_rc != Err.ok) return self.clk_rc;
        if (id != i2c.clock_id_pclkb) return Err.invalid_arg;
        out_hz.* = self.pclkb_hz;
        return Err.ok;
    }

    pub fn init(self: *FakeHal, channel: u8, cfg: *const i2c.HalConfig) u16 {
        self.inits += 1;
        self.last_bus = channel;
        self.last_cfg = cfg.*;
        return self.init_rc;
    }

    pub fn deinit(self: *FakeHal, channel: u8) u16 {
        self.deinits += 1;
        self.last_bus = channel;
        return self.deinit_rc;
    }

    pub fn write(self: *FakeHal, channel: u8, target: u8, data: [*]const u8, len: u32, send_stop: bool) u16 {
        self.last_bus = channel;
        self.last_target = target;
        self.last_send_stop = send_stop;
        if (self.write_rc != Err.ok) return self.write_rc;
        @memcpy(self.tx_buf[0..len], data[0..len]);
        self.tx_len = len;
        return Err.ok;
    }

    pub fn read(self: *FakeHal, channel: u8, target: u8, data: [*]u8, len: u32) u16 {
        self.last_bus = channel;
        self.last_target = target;
        if (self.read_rc != Err.ok) return self.read_rc;
        for (0..len) |idx| {
            data[idx] = self.rx_fill +% @as(u8, @truncate(idx));
        }
        return Err.ok;
    }
};

test "speed translation maps std, fast, and fast-plus and rejects invalid codes" {
    try std.testing.expectEqual(@as(?u32, i2c.BusHz.std), i2c.translateSpeed(i2c.Speed.std));
    try std.testing.expectEqual(@as(?u32, i2c.BusHz.fast), i2c.translateSpeed(i2c.Speed.fast));
    try std.testing.expectEqual(@as(?u32, i2c.BusHz.fast_plus), i2c.translateSpeed(i2c.Speed.fast_plus));
    try std.testing.expectEqual(@as(?u32, null), i2c.translateSpeed(i2c.Speed.none));
    try std.testing.expectEqual(@as(?u32, null), i2c.translateSpeed(4));
}

test "configure enforces three IIC channels and queries PCLKB" {
    var state: i2c.State = .{};
    var hal: FakeHal = .{};

    try std.testing.expectEqual(Err.not_found, state.configure(&hal, 3, .{ .speed = i2c.Speed.std }));
    try std.testing.expectEqual(Err.invalid_arg, state.configure(&hal, 1, .{ .speed = i2c.Speed.none }));

    try std.testing.expectEqual(Err.ok, state.configure(&hal, 1, .{ .speed = i2c.Speed.fast }));
    try std.testing.expectEqual(@as(u32, 1), hal.inits);
    try std.testing.expectEqual(@as(u32, i2c.BusHz.fast), hal.last_cfg.bus_hz);
    try std.testing.expectEqual(@as(u32, 62_500_000), hal.last_cfg.pclkb_hz);
}

test "reconfiguring an open bus deinitializes before reinitializing" {
    var state: i2c.State = .{};
    var hal: FakeHal = .{};

    try std.testing.expectEqual(Err.ok, state.configure(&hal, 0, .{ .speed = i2c.Speed.std }));
    try std.testing.expectEqual(Err.ok, state.configure(&hal, 0, .{ .speed = i2c.Speed.fast_plus }));
    try std.testing.expectEqual(@as(u32, 1), hal.deinits);
    try std.testing.expectEqual(@as(u32, 2), hal.inits);
    try std.testing.expectEqual(@as(u32, i2c.BusHz.fast_plus), hal.last_cfg.bus_hz);
}

test "write enforces 7-bit address, open state, and issues STOP" {
    var state: i2c.State = .{};
    var hal: FakeHal = .{};
    const msg = [_]u8{ 0x0F, 0xAA };

    try std.testing.expectEqual(Err.not_found, state.write(&hal, 3, 0x50, &msg, msg.len));
    try std.testing.expectEqual(Err.invalid_arg, state.write(&hal, 1, 0x80, &msg, msg.len));
    try std.testing.expectEqual(Err.invalid_state, state.write(&hal, 1, 0x50, &msg, msg.len));

    try std.testing.expectEqual(Err.ok, state.configure(&hal, 1, .{ .speed = i2c.Speed.fast }));
    try std.testing.expectEqual(Err.ok, state.write(&hal, 1, 0x50, null, 0));
    try std.testing.expectEqual(Err.invalid_arg, state.write(&hal, 1, 0x50, null, 1));

    try std.testing.expectEqual(Err.ok, state.write(&hal, 1, 0x50, &msg, msg.len));
    try std.testing.expectEqual(@as(u8, 0x50), hal.last_target);
    try std.testing.expect(hal.last_send_stop);
    try std.testing.expectEqualSlices(u8, &msg, hal.tx_buf[0..hal.tx_len]);
}

test "read enforces 7-bit address, open state, and fills caller buffer" {
    var state: i2c.State = .{};
    var hal: FakeHal = .{};
    var buf: [3]u8 = @splat(0);

    try std.testing.expectEqual(Err.not_found, state.read(&hal, 3, 0x50, &buf, buf.len));
    try std.testing.expectEqual(Err.invalid_arg, state.read(&hal, 2, 0xFF, &buf, buf.len));
    try std.testing.expectEqual(Err.invalid_state, state.read(&hal, 2, 0x50, &buf, buf.len));

    try std.testing.expectEqual(Err.ok, state.configure(&hal, 2, .{ .speed = i2c.Speed.std }));
    try std.testing.expectEqual(Err.ok, state.read(&hal, 2, 0x50, null, 0));
    try std.testing.expectEqual(Err.invalid_arg, state.read(&hal, 2, 0x50, null, 1));

    try std.testing.expectEqual(Err.ok, state.read(&hal, 2, 0x6A, &buf, buf.len));
    try std.testing.expectEqual(@as(u8, 0x6A), hal.last_target);
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0x42, 0x43, 0x44 }, &buf);
}

test "NACK and bus errors from HAL propagate unchanged" {
    var state: i2c.State = .{};
    var hal: FakeHal = .{};
    const msg = [_]u8{0x01};
    var buf = [_]u8{0x00};

    try std.testing.expectEqual(Err.ok, state.configure(&hal, 1, .{ .speed = i2c.Speed.fast }));
    hal.write_rc = 0x407; // k_ra8_err_nack
    try std.testing.expectEqual(@as(u16, 0x407), state.write(&hal, 1, 0x50, &msg, 1));
    hal.read_rc = 0x203; // k_ra8_err_hw_timeout
    try std.testing.expectEqual(@as(u16, 0x203), state.read(&hal, 1, 0x50, &buf, 1));
}

test "close tears down open bus and rejects double close" {
    var state: i2c.State = .{};
    var hal: FakeHal = .{};

    try std.testing.expectEqual(Err.not_found, state.close(&hal, 3));
    try std.testing.expectEqual(Err.invalid_state, state.close(&hal, 1));

    try std.testing.expectEqual(Err.ok, state.configure(&hal, 1, .{ .speed = i2c.Speed.std }));
    try std.testing.expectEqual(Err.ok, state.close(&hal, 1));
    try std.testing.expectEqual(@as(u32, 1), hal.deinits);
    try std.testing.expectEqual(Err.invalid_state, state.close(&hal, 1));
}

test "configure rejects zero PCLKB and propagates CGC errors" {
    var state: i2c.State = .{};
    var hal: FakeHal = .{ .pclkb_hz = 0 };

    try std.testing.expectEqual(Err.invalid_arg, state.configure(&hal, 0, .{ .speed = i2c.Speed.std }));
    hal.pclkb_hz = 62_500_000;
    hal.clk_rc = 0x201;
    try std.testing.expectEqual(@as(u16, 0x201), state.configure(&hal, 0, .{ .speed = i2c.Speed.std }));
    try std.testing.expectEqual(@as(u32, 0), hal.inits);
}
