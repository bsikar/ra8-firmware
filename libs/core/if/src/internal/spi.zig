//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig interface facade for `fw_spi`: the `fw_spi` facade exported to C.
//!
//! Everything chip-specific lives behind `fw_spi_iface`, so what is left
//! here is small on purpose: reject a malformed request, refuse an unbound
//! handle, and call the binding. Device indexes are a board fact, so the
//! membrane does not range-check them; the binding owns that and answers
//! `err_not_found` for one it does not carry. The line description is
//! the one thing the membrane refuses on its own account: a zero clock is not
//! a clock, and a zeroed `fw_spi_config` is the shape a caller gets by
//! forgetting to fill one in.

const std = @import("std");
const core = @import("root.zig");

const Err = core.Err;

/// `fw_spi_mode`, `u8`-backed as the header declares it.
pub const Mode = struct {
    pub const none: u8 = 0;
    pub const mode_0: u8 = 1;
    pub const mode_1: u8 = 2;
    pub const mode_2: u8 = 3;
    pub const mode_3: u8 = 4;
    pub const count: u8 = 5;
};

/// Clock ceiling and clock phase mode.
pub const Config = extern struct {
    clock_hz: u32 = 0,
    mode: u8 = 0,
};

/// The narrow ops struct a chip-and-board binding fills.
pub const Iface = extern struct {
    configure: ?*const fn (?*anyopaque, u8, Config) Err,
    write: ?*const fn (?*anyopaque, u8, ?[*]const u8, usize) Err,
    exchange: ?*const fn (?*anyopaque, u8, ?[*]const u8, ?[*]u8, usize) Err,
};

/// The caller-owned binding handle.
pub const Spi = extern struct {
    iface: ?*const Iface = null,
    ctx: ?*anyopaque = null,
    bound: bool = false,
};

// The header pins the config's numeric width and the handle's flag to plain C
// u32/u8 and C bool; both are load-bearing for the layouts above.
comptime {
    std.debug.assert(@sizeOf(Config) == 8);
    std.debug.assert(@sizeOf(bool) == 1);
}

/// Whether a line description names fields this contract enumerates. A zero
/// clock is refused along with anything past the last mode enumerator.
fn cfgValid(cfg: Config) bool {
    return cfg.clock_hz != 0 and cfg.mode != Mode.none and cfg.mode < Mode.count;
}

const Resolved = union(enum) {
    ok: struct { handle: *const Spi, ops: *const Iface },
    err: Err,
};

/// Common entry guard: bound handle and intact vtable.
fn resolve(dev: ?*const Spi) Resolved {
    const handle = dev orelse return .{ .err = core.err_invalid_arg };
    if (!handle.bound) return .{ .err = core.err_not_initialized };
    const ops = handle.iface orelse return .{ .err = core.err_invalid_state };
    return .{ .ok = .{ .handle = handle, .ops = ops } };
}

pub fn bind(dev: ?*Spi, iface: ?*const Iface, ctx: ?*anyopaque) Err {
    const handle = dev orelse return core.err_invalid_arg;
    const ops = iface orelse return core.err_invalid_arg;
    // A NULL op is a malformed binding, not a declined capability: a binding
    // that cannot exchange says so from exchange, not by leaving it unset.
    if (ops.configure == null or ops.write == null or ops.exchange == null) {
        return core.err_invalid_arg;
    }
    handle.iface = ops;
    handle.ctx = ctx;
    handle.bound = true;
    return core.ok;
}

pub fn configure(dev: ?*const Spi, dev_index: u8, cfg: Config) Err {
    if (!cfgValid(cfg)) return core.err_invalid_arg;

    const r = switch (resolve(dev)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.configure orelse return core.err_invalid_state;
    return op(r.handle.ctx, dev_index, cfg);
}

pub fn write(dev: ?*const Spi, dev_index: u8, bytes: ?[*]const u8, len: usize) Err {
    // A zero-byte write asks for nothing; it is satisfied without waking the
    // peripheral, and `bytes` may be NULL because nothing is read.
    if (len == 0) return core.ok;
    const buffer = bytes orelse return core.err_invalid_arg;

    const r = switch (resolve(dev)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.write orelse return core.err_invalid_state;
    return op(r.handle.ctx, dev_index, buffer, len);
}

pub fn exchange(dev: ?*const Spi, dev_index: u8, tx: ?[*]const u8, rx: ?[*]u8, len: usize) Err {
    // A zero-byte exchange asks for nothing; it is satisfied without waking
    // the peripheral.
    if (len == 0) return core.ok;
    // Both directions are the same call; a missing side is a malformed
    // request, not a mode.
    const tx_buf = tx orelse return core.err_invalid_arg;
    const rx_buf = rx orelse return core.err_invalid_arg;

    const r = switch (resolve(dev)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.exchange orelse return core.err_invalid_state;
    return op(r.handle.ctx, dev_index, tx_buf, rx_buf, len);
}

test "bind rejects a null handle, a null ops struct or an incomplete ops struct" {
    var dev: Spi = .{};
    try std.testing.expectEqual(err_invalid_arg, abi.bind(null, &fake_ops, null));
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&dev, null, null));
    try std.testing.expect(!dev.bound);

    const no_configure = Iface{ .configure = null, .write = fakeWrite, .exchange = fakeExchange };
    const no_write = Iface{ .configure = fakeConfigure, .write = null, .exchange = fakeExchange };
    const no_exchange = Iface{ .configure = fakeConfigure, .write = fakeWrite, .exchange = null };
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&dev, &no_configure, null));
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&dev, &no_write, null));
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&dev, &no_exchange, null));
    try std.testing.expect(!dev.bound);
}

test "an unbound handle refuses configure, write and exchange" {
    const dev: Spi = .{};
    try std.testing.expectEqual(err_not_initialized, abi.configure(&dev, 0, mode_8mhz));
    var byte: u8 = 0;
    try std.testing.expectEqual(
        err_not_initialized,
        abi.write(&dev, 0, @as([*]const u8, @ptrCast(&byte)), 1),
    );
    var rx: [8]u8 = @splat(0);
    try std.testing.expectEqual(
        err_not_initialized,
        abi.exchange(&dev, 0, @as([*]const u8, @ptrCast(&byte)), &rx, 1),
    );
}

test "configure refuses a zero clock, a zeroed cfg and an out-of-range mode" {
    var dev = bound();
    var bad = mode_8mhz;
    bad.clock_hz = 0;
    try std.testing.expectEqual(err_invalid_arg, abi.configure(&dev, 0, bad));

    const zeroed = Config{ .clock_hz = 0, .mode = 0 };
    try std.testing.expectEqual(err_invalid_arg, abi.configure(&dev, 0, zeroed));

    var bad_mode = mode_8mhz;
    bad_mode.mode = 9;
    try std.testing.expectEqual(err_invalid_arg, abi.configure(&dev, 0, bad_mode));
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
}

test "configure carries the device and the line through to the binding" {
    var dev = bound();
    try std.testing.expectEqual(ok, abi.configure(&dev, 2, mode_8mhz));
    try std.testing.expectEqual(@as(u8, 2), fake.last_dev);
    try std.testing.expectEqual(@as(u32, 8_000_000), fake.last_cfg.clock_hz);
    try std.testing.expectEqual(@as(u8, abi.Mode.mode_0), fake.last_cfg.mode);

    fake.configure_err = err_not_found;
    try std.testing.expectEqual(err_not_found, abi.configure(&dev, 9, mode_8mhz));
}

test "a zero-byte write or exchange is a no-op that does not wake the binding" {
    var dev = bound();
    try std.testing.expectEqual(ok, abi.write(&dev, 0, null, 0));
    try std.testing.expectEqual(ok, abi.write(&dev, 0, undefined, 0));
    try std.testing.expectEqual(ok, abi.exchange(&dev, 0, null, null, 0));
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
}

test "a null buffer with a nonzero length is refused before the binding" {
    var dev = bound();
    try std.testing.expectEqual(err_invalid_arg, abi.write(&dev, 0, null, 8));

    var rx: [8]u8 = @splat(0);
    try std.testing.expectEqual(err_invalid_arg, abi.exchange(&dev, 0, null, &rx, 8));
    const tx = [_]u8{ 0x9F, 0x00 };
    try std.testing.expectEqual(err_invalid_arg, abi.exchange(&dev, 0, &tx, null, 8));
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
}

test "write carries the bytes through to the binding" {
    var dev = bound();
    const cmd = [_]u8{ 0x9F, 0x00, 0x01 };
    try std.testing.expectEqual(ok, abi.write(&dev, 0, &cmd, cmd.len));
    try std.testing.expectEqual(@as(u32, 1), fake.calls);
    try std.testing.expectEqual(@as(u8, 0), fake.last_dev);
    try std.testing.expectEqual(@as(usize, 3), fake.sent_len);
    try std.testing.expectEqualSlices(u8, &cmd, fake.sent[0..3]);

    fake.write_err = err_busy;
    try std.testing.expectEqual(err_busy, abi.write(&dev, 0, &cmd, cmd.len));
}

test "exchange shifts both directions in one call" {
    var dev = bound();
    const cmd = [_]u8{ 0x9F, 0x00, 0x00 };
    var rx: [3]u8 = @splat(0);
    try std.testing.expectEqual(ok, abi.exchange(&dev, 1, &cmd, &rx, 3));
    try std.testing.expectEqual(@as(u32, 1), fake.calls);
    try std.testing.expectEqual(@as(u8, 1), fake.last_dev);
    try std.testing.expectEqualSlices(u8, &cmd, fake.shifted[0..3]);
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0xA5, 0xA5, 0xA5 }, &rx);

    fake.exchange_err = err_busy;
    try std.testing.expectEqual(err_busy, abi.exchange(&dev, 1, &cmd, &rx, 3));
}

const abi = @This();

const ok = core.ok;
const err_invalid_arg = core.err_invalid_arg;
const err_not_found = core.err_not_found;
const err_not_initialized = core.err_not_initialized;
const err_busy = core.err_busy;

const mode_8mhz = Config{ .clock_hz = 8_000_000, .mode = abi.Mode.mode_0 };

/// What the fake binding was asked, so a vector can assert on it.
const Fake = struct {
    last_dev: u8 = 0,
    last_cfg: Config = .{ .clock_hz = 0, .mode = 0 },
    sent: [16]u8 = @splat(0),
    sent_len: usize = 0,
    shifted: [16]u8 = @splat(0),
    configure_err: u16 = ok,
    write_err: u16 = ok,
    exchange_err: u16 = ok,
    calls: u32 = 0,
};

var fake: Fake = .{};

fn fakeConfigure(ctx: ?*anyopaque, dev: u8, cfg: Config) u16 {
    const state: *Fake = @ptrCast(@alignCast(ctx.?));
    state.calls += 1;
    state.last_dev = dev;
    state.last_cfg = cfg;
    return state.configure_err;
}

fn fakeWrite(ctx: ?*anyopaque, dev: u8, bytes: ?[*]const u8, len: usize) u16 {
    const state: *Fake = @ptrCast(@alignCast(ctx.?));
    state.calls += 1;
    state.last_dev = dev;
    if (state.write_err != ok) return state.write_err;
    if (bytes) |buf| {
        for (0..len) |i| {
            if (i < state.sent.len) state.sent[i] = buf[i];
        }
        state.sent_len = @min(len, state.sent.len);
    }
    return ok;
}

fn fakeExchange(ctx: ?*anyopaque, dev: u8, tx: ?[*]const u8, rx: ?[*]u8, len: usize) u16 {
    const state: *Fake = @ptrCast(@alignCast(ctx.?));
    state.calls += 1;
    state.last_dev = dev;
    if (state.exchange_err != ok) return state.exchange_err;
    if (tx) |src| {
        for (0..len) |i| {
            if (i < state.shifted.len) state.shifted[i] = src[i];
        }
        state.sent_len = @min(len, state.sent.len);
    }
    if (rx) |dst| {
        // A device under a full-duplex read answers 0xA5 per byte.
        for (0..len) |i| dst[i] = 0xA5;
    }
    return ok;
}

const fake_ops = Iface{ .configure = fakeConfigure, .write = fakeWrite, .exchange = fakeExchange };

fn bound() Spi {
    fake = .{};
    var dev: Spi = .{};
    std.debug.assert(abi.bind(&dev, &fake_ops, &fake) == ok);
    return dev;
}
