//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure state and HAL dispatch logic for the RA8 IOPORT GPIO adapter.
//!
//! All HAL calls arrive through `ops` so host tests can drive every branch
//! (pin decoding, direction enforcement, reconfigure release, error rollback)
//! without linking hardware register blocks.

const Err = @import("err").Err;

pub const port_count: u8 = 15;
pub const pin_count: u8 = 16;
pub const slot_count: usize = @as(usize, port_count) * @as(usize, pin_count);

pub const Direction = struct {
    pub const none: u8 = 0;
    pub const input: u8 = 1;
    pub const output: u8 = 2;
};

pub const Pull = struct {
    pub const none: u8 = 0;
    pub const up: u8 = 1;
    pub const down: u8 = 2;
    pub const count: u8 = 3;
};

pub const Level = struct {
    pub const low: u8 = 0;
    pub const high: u8 = 1;
};

pub const PinCfg = extern struct {
    direction: u8,
    pull: u8,
};

pub const Mode = enum(u8) {
    unconfigured = 0,
    input = 1,
    output = 2,
};

pub const State = struct {
    modes: [slot_count]Mode = @splat(.unconfigured),

    pub fn slotFor(pin: u16) ?usize {
        const port: u8 = @truncate(pin >> 8);
        const bit: u8 = @truncate(pin);
        if (port >= port_count or bit >= pin_count) return null;
        return @as(usize, port) * @as(usize, pin_count) + @as(usize, bit);
    }

    pub fn configure(self: *State, ops: anytype, pin: u16, cfg: PinCfg) u16 {
        const slot = slotFor(pin) orelse return Err.not_found;
        if (cfg.pull >= Pull.count) return Err.invalid_arg;
        const target_mode: Mode = switch (cfg.direction) {
            Direction.input => .input,
            Direction.output => .output,
            else => return Err.invalid_arg,
        };

        if (self.modes[slot] != .unconfigured) {
            const rel_err = ops.release(pin);
            if (rel_err != Err.ok) return rel_err;
            self.modes[slot] = .unconfigured;
        }

        const rc = switch (target_mode) {
            .input => ops.inputInit(pin, cfg.pull),
            .output => ops.outputInit(pin, Level.low),
            .unconfigured => unreachable,
        };
        if (rc != Err.ok) return rc;

        self.modes[slot] = target_mode;
        return Err.ok;
    }

    pub fn write(self: *const State, ops: anytype, pin: u16, value: bool) u16 {
        const slot = slotFor(pin) orelse return Err.not_found;
        if (self.modes[slot] != .output) return Err.invalid_state;
        return ops.write(pin, if (value) Level.high else Level.low);
    }

    pub fn read(self: *const State, ops: anytype, pin: u16, out_value: ?*bool) u16 {
        const out = out_value orelse return Err.invalid_arg;
        out.* = false;

        const slot = slotFor(pin) orelse return Err.not_found;
        if (self.modes[slot] == .unconfigured) return Err.invalid_state;

        var raw: u8 = Level.low;
        const rc = ops.read(pin, &raw);
        if (rc != Err.ok) return rc;

        out.* = raw != Level.low;
        return Err.ok;
    }

    pub fn release(self: *State, ops: anytype, pin: u16) u16 {
        const slot = slotFor(pin) orelse return Err.not_found;
        if (self.modes[slot] == .unconfigured) return Err.invalid_state;

        const rc = ops.release(pin);
        if (rc != Err.ok) return rc;

        self.modes[slot] = .unconfigured;
        return Err.ok;
    }
};

// --- tests ---

const std = @import("std");
const gpio = @This();

const FakeHal = struct {
    output_inits: u32 = 0,
    input_inits: u32 = 0,
    writes: u32 = 0,
    reads: u32 = 0,
    releases: u32 = 0,
    last_pin: u16 = 0,
    last_pull: u8 = 0,
    last_level: u8 = 0,
    next_rc: u16 = Err.ok,
    read_level: u8 = gpio.Level.low,

    pub fn outputInit(self: *FakeHal, pin: u16, init_level: u8) u16 {
        self.output_inits += 1;
        self.last_pin = pin;
        self.last_level = init_level;
        return self.next_rc;
    }

    pub fn inputInit(self: *FakeHal, pin: u16, pull: u8) u16 {
        self.input_inits += 1;
        self.last_pin = pin;
        self.last_pull = pull;
        return self.next_rc;
    }

    pub fn write(self: *FakeHal, pin: u16, level: u8) u16 {
        self.writes += 1;
        self.last_pin = pin;
        self.last_level = level;
        return self.next_rc;
    }

    pub fn read(self: *FakeHal, pin: u16, out_level: *u8) u16 {
        self.reads += 1;
        self.last_pin = pin;
        if (self.next_rc != Err.ok) return self.next_rc;
        out_level.* = self.read_level;
        return Err.ok;
    }

    pub fn release(self: *FakeHal, pin: u16) u16 {
        self.releases += 1;
        self.last_pin = pin;
        return self.next_rc;
    }
};

const led1: u16 = (6 << 8) | 0; // P6_00
const sw1: u16 = (0 << 8) | 8; // P0_08

test "slot decoding accepts ports 0..14 and pins 0..15 and rejects out-of-range" {
    try std.testing.expectEqual(@as(?usize, 0), gpio.State.slotFor(0x0000));
    try std.testing.expectEqual(@as(?usize, 239), gpio.State.slotFor((14 << 8) | 15));
    try std.testing.expectEqual(@as(?usize, null), gpio.State.slotFor((15 << 8) | 0));
    try std.testing.expectEqual(@as(?usize, null), gpio.State.slotFor((0 << 8) | 16));
    try std.testing.expectEqual(@as(?usize, null), gpio.State.slotFor(0xFFFF));
}

test "configure rejects invalid pin, direction, or pull without touching HAL" {
    var state: gpio.State = .{};
    var hal: FakeHal = .{};

    try std.testing.expectEqual(
        Err.not_found,
        state.configure(&hal, 0x0F00, .{ .direction = gpio.Direction.output, .pull = gpio.Pull.none }),
    );
    try std.testing.expectEqual(
        Err.invalid_arg,
        state.configure(&hal, led1, .{ .direction = gpio.Direction.none, .pull = gpio.Pull.none }),
    );
    try std.testing.expectEqual(
        Err.invalid_arg,
        state.configure(&hal, led1, .{ .direction = gpio.Direction.input, .pull = gpio.Pull.count }),
    );
    try std.testing.expectEqual(@as(u32, 0), hal.output_inits);
    try std.testing.expectEqual(@as(u32, 0), hal.input_inits);
}

test "output pin configures low, writes high/low, and reads back" {
    var state: gpio.State = .{};
    var hal: FakeHal = .{};

    try std.testing.expectEqual(
        Err.ok,
        state.configure(&hal, led1, .{ .direction = gpio.Direction.output, .pull = gpio.Pull.none }),
    );
    try std.testing.expectEqual(@as(u32, 1), hal.output_inits);
    try std.testing.expectEqual(gpio.Level.low, hal.last_level);

    try std.testing.expectEqual(Err.ok, state.write(&hal, led1, true));
    try std.testing.expectEqual(@as(u32, 1), hal.writes);
    try std.testing.expectEqual(gpio.Level.high, hal.last_level);

    hal.read_level = gpio.Level.high;
    var level = false;
    try std.testing.expectEqual(Err.ok, state.read(&hal, led1, &level));
    try std.testing.expect(level);
}

test "write to unconfigured or input pin returns invalid_state" {
    var state: gpio.State = .{};
    var hal: FakeHal = .{};

    try std.testing.expectEqual(Err.invalid_state, state.write(&hal, sw1, true));
    try std.testing.expectEqual(
        Err.ok,
        state.configure(&hal, sw1, .{ .direction = gpio.Direction.input, .pull = gpio.Pull.up }),
    );
    try std.testing.expectEqual(@as(u32, 1), hal.input_inits);
    try std.testing.expectEqual(gpio.Pull.up, hal.last_pull);

    try std.testing.expectEqual(Err.invalid_state, state.write(&hal, sw1, true));
    try std.testing.expectEqual(@as(u32, 0), hal.writes);
}

test "read validates null output, unconfigured state, and propagates HAL errors" {
    var state: gpio.State = .{};
    var hal: FakeHal = .{};

    try std.testing.expectEqual(Err.invalid_arg, state.read(&hal, sw1, null));

    var level = true;
    try std.testing.expectEqual(Err.invalid_state, state.read(&hal, sw1, &level));
    try std.testing.expect(!level);

    try std.testing.expectEqual(
        Err.ok,
        state.configure(&hal, sw1, .{ .direction = gpio.Direction.input, .pull = gpio.Pull.none }),
    );
    hal.next_rc = 0x204;
    level = true;
    try std.testing.expectEqual(@as(u16, 0x204), state.read(&hal, sw1, &level));
    try std.testing.expect(!level);
}

test "reconfiguring a pin releases prior HAL claim before re-initializing" {
    var state: gpio.State = .{};
    var hal: FakeHal = .{};

    try std.testing.expectEqual(
        Err.ok,
        state.configure(&hal, led1, .{ .direction = gpio.Direction.input, .pull = gpio.Pull.none }),
    );
    try std.testing.expectEqual(@as(u32, 0), hal.releases);

    try std.testing.expectEqual(
        Err.ok,
        state.configure(&hal, led1, .{ .direction = gpio.Direction.output, .pull = gpio.Pull.none }),
    );
    try std.testing.expectEqual(@as(u32, 1), hal.releases);
    try std.testing.expectEqual(@as(u32, 1), hal.output_inits);
    try std.testing.expectEqual(Err.ok, state.write(&hal, led1, true));
}

test "failed configure leaves pin unconfigured" {
    var state: gpio.State = .{};
    var hal: FakeHal = .{ .next_rc = 0x205 };

    try std.testing.expectEqual(
        @as(u16, 0x205),
        state.configure(&hal, led1, .{ .direction = gpio.Direction.output, .pull = gpio.Pull.none }),
    );
    hal.next_rc = Err.ok;
    try std.testing.expectEqual(Err.invalid_state, state.write(&hal, led1, true));
}

test "release clears ownership and rejects double release or bad pin" {
    var state: gpio.State = .{};
    var hal: FakeHal = .{};

    try std.testing.expectEqual(Err.not_found, state.release(&hal, 0xFF00));
    try std.testing.expectEqual(Err.invalid_state, state.release(&hal, led1));

    try std.testing.expectEqual(
        Err.ok,
        state.configure(&hal, led1, .{ .direction = gpio.Direction.output, .pull = gpio.Pull.none }),
    );
    try std.testing.expectEqual(Err.ok, state.release(&hal, led1));
    try std.testing.expectEqual(@as(u32, 1), hal.releases);
    try std.testing.expectEqual(Err.invalid_state, state.release(&hal, led1));
    try std.testing.expectEqual(Err.invalid_state, state.write(&hal, led1, false));
}

test "write and read return not_found for out-of-range pins" {
    var state: gpio.State = .{};
    var hal: FakeHal = .{};
    var level = true;

    try std.testing.expectEqual(Err.not_found, state.write(&hal, 0x0F00, true));
    try std.testing.expectEqual(Err.not_found, state.read(&hal, 0x0010, &level));
    try std.testing.expect(!level);
}
