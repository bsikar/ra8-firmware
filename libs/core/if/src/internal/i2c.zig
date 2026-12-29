//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig interface facade for `fw_i2c`: the `fw_i2c` facade exported to C.
//!
//! Everything chip-specific lives behind `fw_i2c_iface`, so what is left
//! here is small on purpose: reject a malformed request, refuse an unbound
//! handle, and call the binding. Bus indexes are a board fact, so the
//! membrane does not range-check them; the binding owns that and answers
//! `err_not_found` for one it does not carry. Two things are the
//! membrane's own account: a target address wider than 7 bits carries an
//! R/W bit the caller was not asked to set, and a zeroed `fw_i2c_config`
//! is the shape a caller gets by forgetting to fill one in.

const std = @import("std");
const core = @import("root.zig");

const Err = core.Err;

/// `fw_i2c_speed`, `u8`-backed as the header declares it.
pub const Speed = struct {
    pub const none: u8 = 0;
    pub const std: u8 = 1;
    pub const fast: u8 = 2;
    pub const fast_plus: u8 = 3;
    pub const count: u8 = 4;
};

/// The bus speed.
pub const Config = extern struct {
    speed: u8 = 0,
};

/// The narrow ops struct a chip-and-board binding fills.
pub const Iface = extern struct {
    configure: ?*const fn (?*anyopaque, u8, Config) Err,
    write: ?*const fn (?*anyopaque, u8, u8, ?[*]const u8, usize) Err,
    read: ?*const fn (?*anyopaque, u8, u8, ?[*]u8, usize) Err,
};

/// The caller-owned binding handle.
pub const I2c = extern struct {
    iface: ?*const Iface = null,
    ctx: ?*anyopaque = null,
    bound: bool = false,
};

// The header pins the config's numeric width and the handle's flag to plain C
// u8 and C bool; both are load-bearing for the layouts above.
comptime {
    std.debug.assert(@sizeOf(Config) == 1);
    std.debug.assert(@sizeOf(bool) == 1);
}

/// Whether a speed description names a speed this contract enumerates. The
/// zeroed shape is the unconfigured config, refused like any out-of-range
/// value.
fn cfgValid(cfg: Config) bool {
    return cfg.speed != Speed.none and cfg.speed < Speed.count;
}

/// Whether an address is the 7-bit form the datasheets print, no R/W bit.
fn addrValid(target: u8) bool {
    return target <= 0x7F;
}

const Resolved = union(enum) {
    ok: struct { handle: *const I2c, ops: *const Iface },
    err: Err,
};

/// Common entry guard: bound handle and intact vtable.
fn resolve(bus: ?*const I2c) Resolved {
    const handle = bus orelse return .{ .err = core.err_invalid_arg };
    if (!handle.bound) return .{ .err = core.err_not_initialized };
    const ops = handle.iface orelse return .{ .err = core.err_invalid_state };
    return .{ .ok = .{ .handle = handle, .ops = ops } };
}

pub fn bind(bus: ?*I2c, iface: ?*const Iface, ctx: ?*anyopaque) Err {
    const handle = bus orelse return core.err_invalid_arg;
    const ops = iface orelse return core.err_invalid_arg;
    // A NULL op is a malformed binding, not a declined capability: a binding
    // that cannot receive says so from read, not by leaving it unset.
    if (ops.configure == null or ops.write == null or ops.read == null) {
        return core.err_invalid_arg;
    }
    handle.iface = ops;
    handle.ctx = ctx;
    handle.bound = true;
    return core.ok;
}

pub fn configure(bus: ?*const I2c, bus_index: u8, cfg: Config) Err {
    if (!cfgValid(cfg)) return core.err_invalid_arg;

    const r = switch (resolve(bus)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.configure orelse return core.err_invalid_state;
    return op(r.handle.ctx, bus_index, cfg);
}

pub fn write(bus: ?*const I2c, bus_index: u8, target: u8, bytes: ?[*]const u8, len: usize) Err {
    // A zero-byte write asks for nothing; it is satisfied without waking the
    // bus, and `bytes` may be NULL because nothing is read.
    if (len == 0) return core.ok;
    if (!addrValid(target)) return core.err_invalid_arg;
    const buffer = bytes orelse return core.err_invalid_arg;

    const r = switch (resolve(bus)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.write orelse return core.err_invalid_state;
    return op(r.handle.ctx, bus_index, target, buffer, len);
}

pub fn read(bus: ?*const I2c, bus_index: u8, target: u8, out: ?[*]u8, len: usize) Err {
    // A zero-byte read asks for nothing; it is satisfied without waking the
    // bus.
    if (len == 0) return core.ok;
    if (!addrValid(target)) return core.err_invalid_arg;
    const buffer = out orelse return core.err_invalid_arg;

    const r = switch (resolve(bus)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.read orelse return core.err_invalid_state;
    return op(r.handle.ctx, bus_index, target, buffer, len);
}

test "bind rejects a null handle, a null ops struct or an incomplete ops struct" {
    var bus: I2c = .{};
    try std.testing.expectEqual(err_invalid_arg, abi.bind(null, &fake_ops, null));
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&bus, null, null));
    try std.testing.expect(!bus.bound);

    const no_configure = Iface{ .configure = null, .write = fakeWrite, .read = fakeRead };
    const no_write = Iface{ .configure = fakeConfigure, .write = null, .read = fakeRead };
    const no_read = Iface{ .configure = fakeConfigure, .write = fakeWrite, .read = null };
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&bus, &no_configure, null));
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&bus, &no_write, null));
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&bus, &no_read, null));
    try std.testing.expect(!bus.bound);
}

test "an unbound handle refuses configure, write and read" {
    const bus: I2c = .{};
    try std.testing.expectEqual(err_not_initialized, abi.configure(&bus, 0, fast));
    var byte: u8 = 0;
    try std.testing.expectEqual(
        err_not_initialized,
        abi.write(&bus, 0, 0x50, @as([*]const u8, @ptrCast(&byte)), 1),
    );
    var rx: [4]u8 = @splat(0);
    try std.testing.expectEqual(
        err_not_initialized,
        abi.read(&bus, 0, 0x50, &rx, 4),
    );
}

test "configure refuses a zeroed cfg and an out-of-range speed" {
    var bus = bound();
    try std.testing.expectEqual(err_invalid_arg, abi.configure(&bus, 0, .{ .speed = 0 }));
    try std.testing.expectEqual(err_invalid_arg, abi.configure(&bus, 0, .{ .speed = 9 }));
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
}

test "configure carries the bus and the speed through to the binding" {
    var bus = bound();
    try std.testing.expectEqual(ok, abi.configure(&bus, 1, fast));
    try std.testing.expectEqual(@as(u8, 1), fake.last_bus);
    try std.testing.expectEqual(@as(u8, abi.Speed.fast), fake.last_cfg.speed);

    fake.configure_err = err_not_found;
    try std.testing.expectEqual(err_not_found, abi.configure(&bus, 9, fast));
}

test "an address wider than 7 bits is refused before the binding" {
    var bus = bound();
    const tx = [_]u8{0x01};
    var rx: [1]u8 = @splat(0);
    try std.testing.expectEqual(err_invalid_arg, abi.write(&bus, 0, 0x80, &tx, 1));
    try std.testing.expectEqual(err_invalid_arg, abi.write(&bus, 0, 0xFF, &tx, 1));
    try std.testing.expectEqual(err_invalid_arg, abi.read(&bus, 0, 0x80, &rx, 1));
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
}

test "a zero-byte write or read is a no-op that does not wake the bus" {
    var bus = bound();
    try std.testing.expectEqual(ok, abi.write(&bus, 0, 0x50, null, 0));
    try std.testing.expectEqual(ok, abi.write(&bus, 0, 0x50, undefined, 0));
    try std.testing.expectEqual(ok, abi.read(&bus, 0, 0x50, null, 0));
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
}

test "a null buffer with a nonzero length is refused before the binding" {
    var bus = bound();
    try std.testing.expectEqual(err_invalid_arg, abi.write(&bus, 0, 0x50, null, 8));
    // The null receive buffer is the refusal itself; the binding is never
    // reached, so there is nothing to fill.
    try std.testing.expectEqual(err_invalid_arg, abi.read(&bus, 0, 0x50, null, 8));
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
}

test "write carries the target and bytes through to the binding" {
    var bus = bound();
    const reg = [_]u8{ 0x07, 0xD2 };
    try std.testing.expectEqual(ok, abi.write(&bus, 0, 0x68, &reg, reg.len));
    try std.testing.expectEqual(@as(u32, 1), fake.calls);
    try std.testing.expectEqual(@as(u8, 0), fake.last_bus);
    try std.testing.expectEqual(@as(u8, 0x68), fake.last_target);
    try std.testing.expectEqual(@as(usize, 2), fake.sent_len);
    try std.testing.expectEqualSlices(u8, &reg, fake.sent[0..2]);

    fake.write_err = err_busy;
    try std.testing.expectEqual(err_busy, abi.write(&bus, 0, 0x68, &reg, reg.len));
}

test "read carries the target through and fills the whole buffer" {
    var bus = bound();
    var rx: [3]u8 = @splat(0);
    try std.testing.expectEqual(ok, abi.read(&bus, 1, 0x68, &rx, 3));
    try std.testing.expectEqual(@as(u32, 1), fake.calls);
    try std.testing.expectEqual(@as(u8, 1), fake.last_bus);
    try std.testing.expectEqual(@as(u8, 0x68), fake.last_target);
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0x5A, 0x5A, 0x5A }, &rx);

    fake.read_err = err_busy;
    try std.testing.expectEqual(err_busy, abi.read(&bus, 1, 0x68, &rx, 3));
}

const abi = @This();

const ok = core.ok;
const err_invalid_arg = core.err_invalid_arg;
const err_not_found = core.err_not_found;
const err_not_initialized = core.err_not_initialized;
const err_busy = core.err_busy;

const fast = Config{ .speed = abi.Speed.fast };

/// What the fake binding was asked, so a vector can assert on it.
const Fake = struct {
    last_bus: u8 = 0,
    last_target: u8 = 0,
    last_cfg: Config = .{ .speed = 0 },
    sent: [16]u8 = @splat(0),
    sent_len: usize = 0,
    configure_err: u16 = ok,
    write_err: u16 = ok,
    read_err: u16 = ok,
    calls: u32 = 0,
};

var fake: Fake = .{};

fn fakeConfigure(ctx: ?*anyopaque, bus: u8, cfg: Config) u16 {
    const state: *Fake = @ptrCast(@alignCast(ctx.?));
    state.calls += 1;
    state.last_bus = bus;
    state.last_cfg = cfg;
    return state.configure_err;
}

fn fakeWrite(ctx: ?*anyopaque, bus: u8, target: u8, bytes: ?[*]const u8, len: usize) u16 {
    const state: *Fake = @ptrCast(@alignCast(ctx.?));
    state.calls += 1;
    state.last_bus = bus;
    state.last_target = target;
    if (state.write_err != ok) return state.write_err;
    if (bytes) |buf| {
        for (0..len) |i| {
            if (i < state.sent.len) state.sent[i] = buf[i];
        }
        state.sent_len = @min(len, state.sent.len);
    }
    return ok;
}

fn fakeRead(ctx: ?*anyopaque, bus: u8, target: u8, out: ?[*]u8, len: usize) u16 {
    const state: *Fake = @ptrCast(@alignCast(ctx.?));
    state.calls += 1;
    state.last_bus = bus;
    state.last_target = target;
    if (state.read_err != ok) return state.read_err;
    if (out) |buf| {
        for (0..len) |i| buf[i] = 0x5A;
    }
    return ok;
}

const fake_ops = Iface{ .configure = fakeConfigure, .write = fakeWrite, .read = fakeRead };

fn bound() I2c {
    fake = .{};
    var bus: I2c = .{};
    std.debug.assert(abi.bind(&bus, &fake_ops, &fake) == ok);
    return bus;
}
