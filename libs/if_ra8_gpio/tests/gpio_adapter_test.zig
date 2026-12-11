//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests for the RA8 GPIO adapter over a recording fake HAL.

const std = @import("std");
const Err = @import("err").Err;
const gpio = @import("gpio_adapter");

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
