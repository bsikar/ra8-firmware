//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig interface facade for `fw_timer`: the counter half of the timer/PWM
//! split, exported to C. Same story as `fw_if_clock.zig`: a backend hands
//! over an ops table at bind time, the facade snapshots its capabilities
//! then, and every entry point is a guard and a forward.
//!
//! The checks are the value. A backend handed a period wider than its
//! counter does not fail, it truncates, and the interval comes out wrong by a
//! factor nobody notices until something downstream is out of spec. Refusing
//! at the seam turns that into an out-of-range error at the caller's line.

const std = @import("std");
const core = @import("root.zig");

const Err = core.Err;

/// `fw_timer_mode`, `u8`-backed as the header declares it.
pub const Mode = struct {
    pub const none: u8 = 0;
    pub const free_run: u8 = 1;
    pub const one_shot: u8 = 2;
    pub const capture: u8 = 3;
    pub const count: u8 = 4;
};

/// A zero-based board instance.
pub const Ch = extern struct {
    index: u8 = 0,
};

/// What a backend reported at bind time.
pub const Caps = extern struct {
    channel_count: u8 = 0,
    counter_bits: u8 = 0,
    counter_max: u32 = 0,
    has_capture: bool = false,
    has_one_shot: bool = false,
};

/// The ops a chip-and-board binding fills.
pub const Iface = extern struct {
    get_caps: ?*const fn (?*anyopaque, ?*Caps) Err,
    open: ?*const fn (?*anyopaque, Ch, u8, u32) Err,
    close: ?*const fn (?*anyopaque, Ch) Err,
    start: ?*const fn (?*anyopaque, Ch) Err,
    stop: ?*const fn (?*anyopaque, Ch) Err,
    read: ?*const fn (?*anyopaque, Ch, ?*u32) Err,
    set_period: ?*const fn (?*anyopaque, Ch, u32) Err,
    capture_read: ?*const fn (?*anyopaque, Ch, ?*u32) Err,
    /// Whether the count reached its period since the last call; clears it.
    take_wrap: ?*const fn (?*anyopaque, Ch, ?*bool) Err,
};

/// The caller-owned binding handle.
pub const Timer = extern struct {
    iface: ?*const Iface = null,
    ctx: ?*anyopaque = null,
    caps: Caps = .{},
    bound: bool = false,
};

const zero_caps = Caps{};

/// A NULL op is a malformed binding, not a declined capability. Every op is
/// checked by name off the struct, so a tenth op cannot be forgotten here.
fn complete(ops: *const Iface) bool {
    inline for (@typeInfo(Iface).@"struct".field_names) |name| {
        if (@field(ops, name) == null) return false;
    }
    return true;
}

const Resolved = union(enum) {
    ok: struct { handle: *const Timer, ops: *const Iface },
    err: Err,
};

/// Entry guard: non-NULL, bound, valid channel, and intact vtable.
fn resolve(tmr: ?*const Timer, ch: Ch) Resolved {
    const handle = tmr orelse return .{ .err = core.err_invalid_arg };
    if (!handle.bound) return .{ .err = core.err_not_initialized };
    if (ch.index >= handle.caps.channel_count) return .{ .err = core.err_not_found };
    const ops = handle.iface orelse return .{ .err = core.err_invalid_state };
    return .{ .ok = .{ .handle = handle, .ops = ops } };
}

fn periodOk(caps: Caps, period: u32) Err {
    if (period == 0) return core.err_invalid_arg;
    if (period > caps.counter_max) return core.err_out_of_range;
    return core.ok;
}

/// An unenumerated mode is the caller's mistake; a valid one this backend
/// declared absent is the backend's answer.
fn modeOk(caps: Caps, mode: u8) Err {
    if (mode == Mode.none or mode >= Mode.count) return core.err_invalid_arg;
    if (mode == Mode.capture and !caps.has_capture) return core.err_not_supported;
    if (mode == Mode.one_shot and !caps.has_one_shot) return core.err_not_supported;
    return core.ok;
}

pub fn bind(tmr: ?*Timer, iface: ?*const Iface, ctx: ?*anyopaque) Err {
    const handle = tmr orelse return core.err_invalid_arg;
    const ops = iface orelse return core.err_invalid_arg;
    if (!complete(ops)) return core.err_invalid_arg;
    const get_caps_fn = ops.get_caps orelse return core.err_invalid_arg;

    var caps = zero_caps;
    const err = get_caps_fn(ctx, &caps);
    if (err != core.ok) return err;
    // A zero width or limit makes every later period check vacuous.
    if (caps.counter_bits == 0 or caps.counter_max == 0) return core.err_invalid_state;

    handle.* = .{ .iface = ops, .ctx = ctx, .caps = caps, .bound = true };
    return core.ok;
}

pub fn getCaps(tmr: ?*const Timer, out: ?*Caps) Err {
    const dst = out orelse return core.err_invalid_arg;
    dst.* = zero_caps;
    const handle = tmr orelse return core.err_invalid_arg;
    if (!handle.bound) return core.err_not_initialized;
    dst.* = handle.caps;
    return core.ok;
}

pub fn open(tmr: ?*const Timer, ch: Ch, mode: u8, period: u32) Err {
    const r = switch (resolve(tmr, ch)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const mode_err = modeOk(r.handle.caps, mode);
    if (mode_err != core.ok) return mode_err;
    const period_err = periodOk(r.handle.caps, period);
    if (period_err != core.ok) return period_err;
    const op = r.ops.open orelse return core.err_invalid_state;
    return op(r.handle.ctx, ch, mode, period);
}

pub fn close(tmr: ?*const Timer, ch: Ch) Err {
    const r = switch (resolve(tmr, ch)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.close orelse return core.err_invalid_state;
    return op(r.handle.ctx, ch);
}

pub fn start(tmr: ?*const Timer, ch: Ch) Err {
    const r = switch (resolve(tmr, ch)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.start orelse return core.err_invalid_state;
    return op(r.handle.ctx, ch);
}

pub fn stop(tmr: ?*const Timer, ch: Ch) Err {
    const r = switch (resolve(tmr, ch)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.stop orelse return core.err_invalid_state;
    return op(r.handle.ctx, ch);
}

pub fn setPeriod(tmr: ?*const Timer, ch: Ch, period: u32) Err {
    const r = switch (resolve(tmr, ch)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const period_err = periodOk(r.handle.caps, period);
    if (period_err != core.ok) return period_err;
    const op = r.ops.set_period orelse return core.err_invalid_state;
    return op(r.handle.ctx, ch, period);
}

/// Both reads zero their output first, so a caller that ignores the status
/// cannot take a stale count for a fresh one.
pub fn read(tmr: ?*const Timer, ch: Ch, out_counts: ?*u32) Err {
    const out = out_counts orelse return core.err_invalid_arg;
    out.* = 0;
    const r = switch (resolve(tmr, ch)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.read orelse return core.err_invalid_state;
    return forwardCount(op, r.handle.ctx, ch, out);
}

pub fn captureRead(tmr: ?*const Timer, ch: Ch, out_counts: ?*u32) Err {
    const out = out_counts orelse return core.err_invalid_arg;
    out.* = 0;
    const r = switch (resolve(tmr, ch)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    // Declared absent is answered here, so "this backend cannot" never looks
    // like "no edge has arrived yet".
    if (!r.handle.caps.has_capture) return core.err_not_supported;
    const op = r.ops.capture_read orelse return core.err_invalid_state;
    return forwardCount(op, r.handle.ctx, ch, out);
}

/// Sticky until taken, read-and-clear in one call. Writes false first and on
/// every failure, so no stale true leaks to a caller ignoring the status.
pub fn takeWrap(tmr: ?*const Timer, ch: Ch, out_wrapped: ?*bool) Err {
    const out = out_wrapped orelse return core.err_invalid_arg;
    out.* = false;
    const r = switch (resolve(tmr, ch)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.take_wrap orelse return core.err_invalid_state;
    var wrapped = false;
    const err = op(r.handle.ctx, ch, &wrapped);
    if (err != core.ok) return err;
    out.* = wrapped;
    return core.ok;
}

fn forwardCount(
    op: *const fn (?*anyopaque, Ch, ?*u32) Err,
    ctx: ?*anyopaque,
    ch: Ch,
    out: *u32,
) Err {
    var counts: u32 = 0;
    const err = op(ctx, ch, &counts);
    if (err != core.ok) return err;
    out.* = counts;
    return core.ok;
}

test "bind snapshots the backend's caps" {
    const tmr = bound();
    try std.testing.expect(tmr.bound);
    try std.testing.expectEqual(@as(u32, 0xFFFF), tmr.caps.counter_max);
    try std.testing.expectEqual(@as(u8, 2), tmr.caps.channel_count);
}

test "bind refuses a NULL handle or ops table" {
    fake = .{};
    var tmr: Timer = .{};
    try std.testing.expectEqual(err_invalid_arg, abi.bind(null, &fake_ops, &fake));
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&tmr, null, &fake));
    try std.testing.expect(!tmr.bound);
}

test "bind refuses any single unset op" {
    inline for (@typeInfo(Iface).@"struct".field_names) |name| {
        fake = .{};
        var tmr: Timer = .{};
        var partial = fake_ops;
        @field(partial, name) = null;
        try std.testing.expectEqual(err_invalid_arg, abi.bind(&tmr, &partial, &fake));
        try std.testing.expect(!tmr.bound);
    }
}

test "bind forwards a caps failure and stays unbound" {
    fake = .{ .caps_err = err_backend };
    var tmr: Timer = .{};
    try std.testing.expectEqual(err_backend, abi.bind(&tmr, &fake_ops, &fake));
    try std.testing.expect(!tmr.bound);
}

test "bind refuses a zero counter width or limit" {
    var tmr: Timer = .{};
    fake = .{};
    fake.caps.counter_bits = 0;
    try std.testing.expectEqual(err_invalid_state, abi.bind(&tmr, &fake_ops, &fake));
    fake = .{};
    fake.caps.counter_max = 0;
    try std.testing.expectEqual(err_invalid_state, abi.bind(&tmr, &fake_ops, &fake));
    try std.testing.expect(!tmr.bound);
}

test "a zeroed handle is an error return, not a jump through null" {
    const tmr: Timer = .{};
    var counts: u32 = 99;
    try std.testing.expectEqual(err_not_initialized, abi.start(&tmr, ch0));
    try std.testing.expectEqual(err_not_initialized, abi.open(&tmr, ch0, Mode.free_run, 10));
    try std.testing.expectEqual(err_not_initialized, abi.read(&tmr, ch0, &counts));
    try std.testing.expectEqual(@as(u32, 0), counts);
    try std.testing.expectEqual(err_invalid_arg, abi.stop(null, ch0));
}

test "get_caps zeroes its output on an unbound handle" {
    const tmr: Timer = .{};
    var caps = Caps{ .channel_count = 9, .counter_bits = 9, .counter_max = 9, .has_capture = true, .has_one_shot = true };
    try std.testing.expectEqual(err_not_initialized, abi.getCaps(&tmr, &caps));
    try std.testing.expectEqual(@as(u32, 0), caps.counter_max);
    try std.testing.expectEqual(err_invalid_arg, abi.getCaps(&tmr, null));
}

test "a channel the board does not carry is not_found on every op" {
    const tmr = bound();
    const missing = Ch{ .index = 2 };
    var counts: u32 = 0;
    try std.testing.expectEqual(err_not_found, abi.open(&tmr, missing, Mode.free_run, 10));
    try std.testing.expectEqual(err_not_found, abi.close(&tmr, missing));
    try std.testing.expectEqual(err_not_found, abi.start(&tmr, missing));
    try std.testing.expectEqual(err_not_found, abi.stop(&tmr, missing));
    try std.testing.expectEqual(err_not_found, abi.read(&tmr, missing, &counts));
    try std.testing.expectEqual(err_not_found, abi.setPeriod(&tmr, missing, 10));
    try std.testing.expectEqual(err_not_found, abi.captureRead(&tmr, missing, &counts));
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
}

test "a period wider than the counter is refused, not truncated" {
    const tmr = bound();
    try std.testing.expectEqual(err_out_of_range, abi.open(&tmr, ch0, Mode.free_run, 0x10000));
    try std.testing.expectEqual(err_out_of_range, abi.setPeriod(&tmr, ch0, 0x10000));
    try std.testing.expectEqual(err_invalid_arg, abi.open(&tmr, ch0, Mode.free_run, 0));
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
    try std.testing.expectEqual(ok, abi.setPeriod(&tmr, ch1, 0xFFFF));
    try std.testing.expectEqual(@as(u32, 0xFFFF), fake.last_period);
}

test "an unenumerated mode is an argument error" {
    const tmr = bound();
    try std.testing.expectEqual(err_invalid_arg, abi.open(&tmr, ch0, Mode.none, 10));
    try std.testing.expectEqual(err_invalid_arg, abi.open(&tmr, ch0, Mode.count, 10));
    try std.testing.expectEqual(err_invalid_arg, abi.open(&tmr, ch0, 0xFF, 10));
}

test "a valid mode the backend declared absent is not_supported" {
    var tmr = bound();
    tmr.caps.has_capture = false;
    tmr.caps.has_one_shot = false;
    try std.testing.expectEqual(err_not_supported, abi.open(&tmr, ch0, Mode.capture, 10));
    try std.testing.expectEqual(err_not_supported, abi.open(&tmr, ch0, Mode.one_shot, 10));
    try std.testing.expectEqual(ok, abi.open(&tmr, ch0, Mode.free_run, 10));
    try std.testing.expectEqual(Mode.free_run, fake.last_mode);
}

test "start, stop and close forward the backend's answer" {
    const tmr = bound();
    try std.testing.expectEqual(ok, abi.start(&tmr, ch0));
    try std.testing.expectEqual(ok, abi.stop(&tmr, ch0));
    try std.testing.expectEqual(ok, abi.close(&tmr, ch0));
    fake.op_err = err_backend;
    try std.testing.expectEqual(err_backend, abi.start(&tmr, ch1));
    try std.testing.expectEqual(@as(u32, 4), fake.calls);
}

test "read passes the count through, and zeroes it on failure" {
    const tmr = bound();
    var counts: u32 = 0;
    try std.testing.expectEqual(ok, abi.read(&tmr, ch0, &counts));
    try std.testing.expectEqual(@as(u32, 1234), counts);
    fake.op_err = err_backend;
    try std.testing.expectEqual(err_backend, abi.read(&tmr, ch0, &counts));
    try std.testing.expectEqual(@as(u32, 0), counts);
    try std.testing.expectEqual(err_invalid_arg, abi.read(&tmr, ch0, null));
}

test "capture_read answers declared-absent itself, before the backend" {
    var tmr = bound();
    var counts: u32 = 7;
    tmr.caps.has_capture = false;
    try std.testing.expectEqual(err_not_supported, abi.captureRead(&tmr, ch0, &counts));
    try std.testing.expectEqual(@as(u32, 0), counts);
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
    tmr.caps.has_capture = true;
    try std.testing.expectEqual(ok, abi.captureRead(&tmr, ch0, &counts));
    try std.testing.expectEqual(@as(u32, 1234), counts);
}

test "take_wrap reports once, and writes false on every failure" {
    const tmr = bound();
    var wrapped = false;
    try std.testing.expectEqual(ok, abi.takeWrap(&tmr, ch0, &wrapped));
    try std.testing.expect(wrapped);
    try std.testing.expectEqual(ok, abi.takeWrap(&tmr, ch0, &wrapped));
    try std.testing.expect(!wrapped);
    fake.wrapped = true;
    fake.op_err = err_backend;
    wrapped = true;
    try std.testing.expectEqual(err_backend, abi.takeWrap(&tmr, ch0, &wrapped));
    try std.testing.expect(!wrapped);
    try std.testing.expectEqual(err_invalid_arg, abi.takeWrap(&tmr, ch0, null));
}

test "take_wrap guards answer before the backend" {
    var tmr = bound();
    var wrapped = true;
    try std.testing.expectEqual(err_not_found, abi.takeWrap(&tmr, .{ .index = 200 }, &wrapped));
    try std.testing.expect(!wrapped);
    tmr.bound = false;
    wrapped = true;
    try std.testing.expectEqual(err_not_initialized, abi.takeWrap(&tmr, ch0, &wrapped));
    try std.testing.expect(!wrapped);
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
}

test "layouts match the header" {
    try std.testing.expectEqual(@as(usize, 1), @sizeOf(Ch));
    try std.testing.expectEqual(@as(usize, 12), @sizeOf(Caps));
    try std.testing.expectEqual(@as(usize, 0), @offsetOf(Caps, "channel_count"));
    try std.testing.expectEqual(@as(usize, 1), @offsetOf(Caps, "counter_bits"));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(Caps, "counter_max"));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(Caps, "has_capture"));
    try std.testing.expectEqual(@as(usize, 9), @offsetOf(Caps, "has_one_shot"));
    try std.testing.expectEqual(@as(usize, 9 * @sizeOf(usize)), @sizeOf(Iface));
    try std.testing.expectEqual(2 * @sizeOf(usize), @offsetOf(Timer, "caps"));
    try std.testing.expectEqual(2 * @sizeOf(usize) + 12, @offsetOf(Timer, "bound"));
}

const abi = @This();

const ok = core.ok;
const err_invalid_arg = core.err_invalid_arg;
const err_invalid_state = core.err_invalid_state;
const err_not_found = core.err_not_found;
const err_not_supported = core.err_not_supported;
const err_not_initialized = core.err_not_initialized;
const err_out_of_range = core.err_out_of_range;
const err_backend = core.err_hw_init_failed;

const ch0 = Ch{ .index = 0 };
const ch1 = Ch{ .index = 1 };

const Fake = struct {
    caps: Caps = .{
        .channel_count = 2,
        .counter_bits = 16,
        .counter_max = 0xFFFF,
        .has_capture = true,
        .has_one_shot = true,
    },
    caps_err: u16 = ok,
    op_err: u16 = ok,
    counts: u32 = 1234,
    calls: u32 = 0,
    last_mode: u8 = 0,
    last_period: u32 = 0,
    wrapped: bool = true,
};

var fake: Fake = .{};

fn state(ctx: ?*anyopaque) *Fake {
    return @ptrCast(@alignCast(ctx.?));
}

fn fakeCaps(ctx: ?*anyopaque, out: ?*Caps) u16 {
    const s = state(ctx);
    if (s.caps_err != ok) return s.caps_err;
    out.?.* = s.caps;
    return ok;
}

fn fakeOpen(ctx: ?*anyopaque, _: Ch, mode: u8, period: u32) u16 {
    const s = state(ctx);
    s.calls += 1;
    s.last_mode = mode;
    s.last_period = period;
    return s.op_err;
}

fn fakeCh(ctx: ?*anyopaque, _: Ch) u16 {
    const s = state(ctx);
    s.calls += 1;
    return s.op_err;
}

fn fakePeriod(ctx: ?*anyopaque, _: Ch, period: u32) u16 {
    const s = state(ctx);
    s.calls += 1;
    s.last_period = period;
    return s.op_err;
}

fn fakeRead(ctx: ?*anyopaque, _: Ch, out: ?*u32) u16 {
    const s = state(ctx);
    s.calls += 1;
    if (s.op_err != ok) return s.op_err;
    out.?.* = s.counts;
    return ok;
}

fn fakeWrap(ctx: ?*anyopaque, _: Ch, out: ?*bool) u16 {
    const s = state(ctx);
    s.calls += 1;
    if (s.op_err != ok) return s.op_err;
    out.?.* = s.wrapped;
    s.wrapped = false;
    return ok;
}

const fake_ops = Iface{
    .get_caps = fakeCaps,
    .open = fakeOpen,
    .close = fakeCh,
    .start = fakeCh,
    .stop = fakeCh,
    .read = fakeRead,
    .set_period = fakePeriod,
    .capture_read = fakeRead,
    .take_wrap = fakeWrap,
};

fn bound() Timer {
    fake = .{};
    var tmr: Timer = .{};
    std.debug.assert(abi.bind(&tmr, &fake_ops, &fake) == ok);
    return tmr;
}
