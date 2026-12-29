//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig interface facade for `fw_gpio`: the `fw_gpio` facade exported to C.
//!
//! Everything chip-specific lives behind `fw_gpio_iface`, so what is left
//! here is small on purpose: reject a malformed request, refuse an unbound
//! handle, and call the binding. Pin numbers are a board fact, so the
//! membrane does not range-check them; the binding owns that and answers
//! `err_not_found` for a pin it does not carry. Direction is the one
//! thing the membrane refuses on its own account: a zeroed `fw_gpio_pin_cfg`
//! is the shape a caller gets by forgetting to fill one in, and answering it
//! would hide that mistake. The pull's `none` is a real answer and passes.

const std = @import("std");
const core = @import("root.zig");

const Err = core.Err;

/// `fw_gpio_direction`, `u8`-backed as the header declares it.
pub const Direction = struct {
    pub const none: u8 = 0;
    pub const input: u8 = 1;
    pub const output: u8 = 2;
    pub const count: u8 = 3;
};

/// `fw_gpio_pull`, `u8`-backed as the header declares it.
pub const Pull = struct {
    pub const none: u8 = 0;
    pub const up: u8 = 1;
    pub const down: u8 = 2;
    pub const count: u8 = 3;
};

/// Direction and pull for one pin.
pub const PinCfg = extern struct {
    direction: u8 = 0,
    pull: u8 = 0,
};

/// The narrow ops struct a chip-and-board binding fills.
pub const Iface = extern struct {
    configure: ?*const fn (?*anyopaque, u16, PinCfg) Err,
    write: ?*const fn (?*anyopaque, u16, bool) Err,
    read: ?*const fn (?*anyopaque, u16, ?*bool) Err,
};

/// The caller-owned binding handle.
pub const Gpio = extern struct {
    iface: ?*const Iface = null,
    ctx: ?*anyopaque = null,
    bound: bool = false,
};

// The header pins both enumerations and the handle's flag to plain C u8
// and C bool; both are load-bearing for the layouts above.
comptime {
    std.debug.assert(@sizeOf(PinCfg) == 2);
    std.debug.assert(@sizeOf(bool) == 1);
}

/// Whether a configuration names a direction this contract enumerates and a
/// pull it accepts. `direction_none` is rejected along with anything
/// past the last enumerator; the pull's `none` is a real answer.
fn cfgValid(cfg: PinCfg) bool {
    const direction_ok = cfg.direction != Direction.none and cfg.direction < Direction.count;
    const pull_ok = cfg.pull < Pull.count;
    return direction_ok and pull_ok;
}

pub fn bind(gpio: ?*Gpio, iface: ?*const Iface, ctx: ?*anyopaque) Err {
    const handle = gpio orelse return core.err_invalid_arg;
    const ops = iface orelse return core.err_invalid_arg;
    // A NULL op is a malformed binding, not a declined capability: a binding
    // that cannot read says so from read, not by leaving it unset.
    if (ops.configure == null or ops.write == null or ops.read == null) {
        return core.err_invalid_arg;
    }
    handle.iface = ops;
    handle.ctx = ctx;
    handle.bound = true;
    return core.ok;
}

pub fn configure(gpio: ?*const Gpio, pin: u16, cfg: PinCfg) Err {
    // A zeroed cfg is a forgotten fill-in, not a configuration.
    if (!cfgValid(cfg)) return core.err_invalid_arg;

    const r = switch (resolve(gpio)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.configure orelse return core.err_invalid_state;
    return op(r.handle.ctx, pin, cfg);
}

pub fn write(gpio: ?*const Gpio, pin: u16, value: bool) Err {
    const r = switch (resolve(gpio)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.write orelse return core.err_invalid_state;
    return op(r.handle.ctx, pin, value);
}

pub fn read(gpio: ?*const Gpio, pin: u16, out_value: ?*bool) Err {
    const out = out_value orelse return core.err_invalid_arg;
    out.* = false;

    const r = switch (resolve(gpio)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.read orelse return core.err_invalid_state;

    var value = false;
    const err = op(r.handle.ctx, pin, &value);
    if (err != core.ok) return err;
    out.* = value;
    return core.ok;
}

const Resolved = union(enum) {
    ok: struct { handle: *const Gpio, ops: *const Iface },
    err: Err,
};

/// Common entry guard: bound handle and intact vtable.
fn resolve(gpio: ?*const Gpio) Resolved {
    const handle = gpio orelse return .{ .err = core.err_invalid_arg };
    if (!handle.bound) return .{ .err = core.err_not_initialized };
    const ops = handle.iface orelse return .{ .err = core.err_invalid_state };
    return .{ .ok = .{ .handle = handle, .ops = ops } };
}

test "bind rejects a null handle, a null ops struct or an incomplete ops struct" {
    var gpio: Gpio = .{};
    try std.testing.expectEqual(err_invalid_arg, abi.bind(null, &fake_ops, null));
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&gpio, null, null));
    try std.testing.expect(!gpio.bound);

    const no_configure = Iface{ .configure = null, .write = fakeWrite, .read = fakeRead };
    const no_write = Iface{ .configure = fakeConfigure, .write = null, .read = fakeRead };
    const no_read = Iface{ .configure = fakeConfigure, .write = fakeWrite, .read = null };
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&gpio, &no_configure, null));
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&gpio, &no_write, null));
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&gpio, &no_read, null));
    try std.testing.expect(!gpio.bound);
}

test "an unbound handle refuses configure, write and read" {
    const gpio: Gpio = .{};
    try std.testing.expectEqual(err_not_initialized, abi.configure(&gpio, 0, input_no_pull));
    try std.testing.expectEqual(err_not_initialized, abi.write(&gpio, 0, true));
    var level = true;
    try std.testing.expectEqual(err_not_initialized, abi.read(&gpio, 0, &level));
    try std.testing.expect(!level);
}

test "configure refuses a zeroed cfg and a direction past the enumeration" {
    var gpio = bound();
    try std.testing.expectEqual(err_invalid_arg, abi.configure(&gpio, 0, PinCfg{ .direction = 0, .pull = 0 }));
    const bad_direction = PinCfg{ .direction = 9, .pull = abi.Pull.none };
    try std.testing.expectEqual(err_invalid_arg, abi.configure(&gpio, 0, bad_direction));
    // The pull's none is a real answer, and a pull past its enumeration is not.
    try std.testing.expectEqual(ok, abi.configure(&gpio, 0, input_no_pull));
    const bad_pull = PinCfg{ .direction = abi.Direction.input, .pull = 7 };
    try std.testing.expectEqual(err_invalid_arg, abi.configure(&gpio, 0, bad_pull));
    try std.testing.expectEqual(@as(u32, 1), fake.calls);
}

test "configure carries the pin and the cfg through to the binding" {
    var gpio = bound();
    const cfg = PinCfg{ .direction = abi.Direction.input, .pull = abi.Pull.up };
    try std.testing.expectEqual(ok, abi.configure(&gpio, 3, cfg));
    try std.testing.expectEqual(@as(u16, 3), fake.last_pin);
    try std.testing.expectEqual(@as(u8, abi.Direction.input), fake.last_cfg.direction);
    try std.testing.expectEqual(@as(u8, abi.Pull.up), fake.last_cfg.pull);

    fake.configure_err = err_not_found;
    try std.testing.expectEqual(err_not_found, abi.configure(&gpio, 99, cfg));
}

test "write carries the pin and the level through to the binding" {
    var gpio = bound();
    try std.testing.expectEqual(ok, abi.write(&gpio, 5, true));
    try std.testing.expectEqual(@as(u16, 5), fake.last_pin);
    try std.testing.expect(fake.last_written);

    try std.testing.expectEqual(ok, abi.write(&gpio, 5, false));
    try std.testing.expect(!fake.last_written);

    fake.write_err = err_invalid_state;
    try std.testing.expectEqual(err_invalid_state, abi.write(&gpio, 5, true));
}

test "read reports the binding's answer and clears out_value first" {
    var gpio = bound();
    var level = false;
    try std.testing.expectEqual(ok, abi.read(&gpio, 2, &level));
    try std.testing.expect(level);
    try std.testing.expectEqual(@as(u16, 2), fake.last_pin);

    fake.level = false;
    try std.testing.expectEqual(ok, abi.read(&gpio, 2, &level));
    try std.testing.expect(!level);

    fake.read_err = err_not_found;
    level = true;
    try std.testing.expectEqual(err_not_found, abi.read(&gpio, 99, &level));
    try std.testing.expect(!level);

    try std.testing.expectEqual(err_invalid_arg, abi.read(&gpio, 2, null));
}

const abi = @This();

const ok = core.ok;
const err_invalid_arg = core.err_invalid_arg;
const err_not_found = core.err_not_found;
const err_not_initialized = core.err_not_initialized;
const err_invalid_state = core.err_invalid_state;

const input_no_pull = PinCfg{ .direction = abi.Direction.input, .pull = abi.Pull.none };
const output_no_pull = PinCfg{ .direction = abi.Direction.output, .pull = abi.Pull.none };

/// What the fake binding was asked, so a vector can assert on it.
const Fake = struct {
    last_pin: u16 = 0,
    last_cfg: PinCfg = .{ .direction = 0, .pull = 0 },
    last_written: bool = false,
    level: bool = true,
    configure_err: u16 = ok,
    write_err: u16 = ok,
    read_err: u16 = ok,
    calls: u32 = 0,
};

var fake: Fake = .{};

fn fakeConfigure(ctx: ?*anyopaque, pin: u16, cfg: PinCfg) u16 {
    const state: *Fake = @ptrCast(@alignCast(ctx.?));
    state.calls += 1;
    state.last_pin = pin;
    state.last_cfg = cfg;
    return state.configure_err;
}

fn fakeWrite(ctx: ?*anyopaque, pin: u16, value: bool) u16 {
    const state: *Fake = @ptrCast(@alignCast(ctx.?));
    state.calls += 1;
    state.last_pin = pin;
    state.last_written = value;
    return state.write_err;
}

fn fakeRead(ctx: ?*anyopaque, pin: u16, out_value: ?*bool) u16 {
    const state: *Fake = @ptrCast(@alignCast(ctx.?));
    state.calls += 1;
    state.last_pin = pin;
    if (state.read_err != ok) return state.read_err;
    out_value.?.* = state.level;
    return ok;
}

const fake_ops = Iface{ .configure = fakeConfigure, .write = fakeWrite, .read = fakeRead };

fn bound() Gpio {
    fake = .{};
    var gpio: Gpio = .{};
    std.debug.assert(abi.bind(&gpio, &fake_ops, &fake) == ok);
    return gpio;
}
