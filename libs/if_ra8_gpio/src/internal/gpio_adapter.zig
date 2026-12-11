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
