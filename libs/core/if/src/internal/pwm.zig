//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig interface facade for `fw_pwm`: the pin-driving half of the timer/PWM
//! split, exported to C. Same shape as `fw_if_timer.zig`: caps are
//! snapshotted at bind, and every entry point is a guard and a forward.
//!
//! Duty is a Q16 ratio of the period, not a compare count, so retuning the
//! period keeps the duty; the binding owns the scaling to counts. Polarity
//! is fixed at open, since flipping it mid-run is a glitch on the pin.

const std = @import("std");
const core = @import("root.zig");

const Err = core.Err;

/// `fw_pwm_duty` scale: 65536 is exactly 100%, so the range is inclusive.
pub const Duty = struct {
    pub const full: u32 = 65536;
};

/// `fw_pwm_polarity`, `u8`-backed as the header declares it.
pub const Polarity = struct {
    pub const none: u8 = 0;
    pub const active_high: u8 = 1;
    pub const active_low: u8 = 2;
    pub const count: u8 = 3;
};

/// A zero-based board output.
pub const Ch = extern struct {
    index: u8 = 0,
};

/// What a backend reported at bind time.
pub const Caps = extern struct {
    channel_count: u8 = 0,
    counter_bits: u8 = 0,
    period_max: u32 = 0,
    has_active_low: bool = false,
};

/// The ops a chip-and-board binding fills.
pub const Iface = extern struct {
    get_caps: ?*const fn (?*anyopaque, ?*Caps) Err,
    open: ?*const fn (?*anyopaque, Ch, u32, u8) Err,
    close: ?*const fn (?*anyopaque, Ch) Err,
    start: ?*const fn (?*anyopaque, Ch) Err,
    stop: ?*const fn (?*anyopaque, Ch) Err,
    set_period: ?*const fn (?*anyopaque, Ch, u32) Err,
    set_duty: ?*const fn (?*anyopaque, Ch, u32) Err,
};

/// The caller-owned binding handle.
pub const Pwm = extern struct {
    iface: ?*const Iface = null,
    ctx: ?*anyopaque = null,
    caps: Caps = .{},
    bound: bool = false,
};

const zero_caps = Caps{};

/// A NULL op is a malformed binding; checked off the struct's own fields.
fn complete(ops: *const Iface) bool {
    inline for (@typeInfo(Iface).@"struct".field_names) |name| {
        if (@field(ops, name) == null) return false;
    }
    return true;
}

const Resolved = union(enum) {
    ok: struct { handle: *const Pwm, ops: *const Iface },
    err: Err,
};

/// Entry guard: non-NULL, bound, valid channel, and intact vtable.
fn resolve(pwm: ?*const Pwm, ch: Ch) Resolved {
    const handle = pwm orelse return .{ .err = core.err_invalid_arg };
    if (!handle.bound) return .{ .err = core.err_not_initialized };
    if (ch.index >= handle.caps.channel_count) return .{ .err = core.err_not_found };
    const ops = handle.iface orelse return .{ .err = core.err_invalid_state };
    return .{ .ok = .{ .handle = handle, .ops = ops } };
}

fn periodOk(caps: Caps, period: u32) Err {
    if (period == 0) return core.err_invalid_arg;
    if (period > caps.period_max) return core.err_out_of_range;
    return core.ok;
}

fn polarityOk(caps: Caps, pol: u8) Err {
    if (pol == Polarity.none or pol >= Polarity.count) return core.err_invalid_arg;
    if (pol == Polarity.active_low and !caps.has_active_low) return core.err_not_supported;
    return core.ok;
}

pub fn bind(pwm: ?*Pwm, iface: ?*const Iface, ctx: ?*anyopaque) Err {
    const handle = pwm orelse return core.err_invalid_arg;
    const ops = iface orelse return core.err_invalid_arg;
    if (!complete(ops)) return core.err_invalid_arg;
    const get_caps_fn = ops.get_caps orelse return core.err_invalid_arg;

    var caps = zero_caps;
    const err = get_caps_fn(ctx, &caps);
    if (err != core.ok) return err;
    // A zero width or period_max makes every later period check vacuous.
    if (caps.counter_bits == 0 or caps.period_max == 0) return core.err_invalid_state;

    handle.* = .{ .iface = ops, .ctx = ctx, .caps = caps, .bound = true };
    return core.ok;
}

pub fn getCaps(pwm: ?*const Pwm, out: ?*Caps) Err {
    const dst = out orelse return core.err_invalid_arg;
    dst.* = zero_caps;
    const handle = pwm orelse return core.err_invalid_arg;
    if (!handle.bound) return core.err_not_initialized;
    dst.* = handle.caps;
    return core.ok;
}

pub fn open(pwm: ?*const Pwm, ch: Ch, period: u32, pol: u8) Err {
    const r = switch (resolve(pwm, ch)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const pol_err = polarityOk(r.handle.caps, pol);
    if (pol_err != core.ok) return pol_err;
    const period_err = periodOk(r.handle.caps, period);
    if (period_err != core.ok) return period_err;
    const op = r.ops.open orelse return core.err_invalid_state;
    return op(r.handle.ctx, ch, period, pol);
}

pub fn close(pwm: ?*const Pwm, ch: Ch) Err {
    const r = switch (resolve(pwm, ch)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.close orelse return core.err_invalid_state;
    return op(r.handle.ctx, ch);
}

pub fn start(pwm: ?*const Pwm, ch: Ch) Err {
    const r = switch (resolve(pwm, ch)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.start orelse return core.err_invalid_state;
    return op(r.handle.ctx, ch);
}

pub fn stop(pwm: ?*const Pwm, ch: Ch) Err {
    const r = switch (resolve(pwm, ch)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.stop orelse return core.err_invalid_state;
    return op(r.handle.ctx, ch);
}

pub fn setPeriod(pwm: ?*const Pwm, ch: Ch, period: u32) Err {
    const r = switch (resolve(pwm, ch)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const period_err = periodOk(r.handle.caps, period);
    if (period_err != core.ok) return period_err;
    const op = r.ops.set_period orelse return core.err_invalid_state;
    return op(r.handle.ctx, ch, period);
}

pub fn setDuty(pwm: ?*const Pwm, ch: Ch, duty: u32) Err {
    const r = switch (resolve(pwm, ch)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    // Above full scale has no waveform; a backend scaling it would wrap.
    if (duty > Duty.full) return core.err_out_of_range;
    const op = r.ops.set_duty orelse return core.err_invalid_state;
    return op(r.handle.ctx, ch, duty);
}

test "bind snapshots the backend's caps" {
    const pwm = bound();
    try std.testing.expect(pwm.bound);
    try std.testing.expectEqual(@as(u32, 1_000_000), pwm.caps.period_max);
}

test "bind refuses a NULL handle or ops table" {
    fake = .{};
    var pwm: Pwm = .{};
    try std.testing.expectEqual(err_invalid_arg, abi.bind(null, &fake_ops, &fake));
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&pwm, null, &fake));
    try std.testing.expect(!pwm.bound);
}

test "bind refuses any single unset op" {
    inline for (@typeInfo(Iface).@"struct".field_names) |name| {
        fake = .{};
        var pwm: Pwm = .{};
        var partial = fake_ops;
        @field(partial, name) = null;
        try std.testing.expectEqual(err_invalid_arg, abi.bind(&pwm, &partial, &fake));
        try std.testing.expect(!pwm.bound);
    }
}

test "bind forwards a caps failure and refuses zero width or period_max" {
    var pwm: Pwm = .{};
    fake = .{ .caps_err = err_backend };
    try std.testing.expectEqual(err_backend, abi.bind(&pwm, &fake_ops, &fake));
    fake = .{};
    fake.caps.counter_bits = 0;
    try std.testing.expectEqual(err_invalid_state, abi.bind(&pwm, &fake_ops, &fake));
    fake = .{};
    fake.caps.period_max = 0;
    try std.testing.expectEqual(err_invalid_state, abi.bind(&pwm, &fake_ops, &fake));
    try std.testing.expect(!pwm.bound);
}

test "a zeroed handle is an error return, not a jump through null" {
    const pwm: Pwm = .{};
    try std.testing.expectEqual(err_not_initialized, abi.start(&pwm, ch0));
    try std.testing.expectEqual(err_not_initialized, abi.setDuty(&pwm, ch0, 0));
    try std.testing.expectEqual(err_invalid_arg, abi.stop(null, ch0));
    var caps = Caps{ .channel_count = 9, .counter_bits = 9, .period_max = 9, .has_active_low = true };
    try std.testing.expectEqual(err_not_initialized, abi.getCaps(&pwm, &caps));
    try std.testing.expectEqual(@as(u32, 0), caps.period_max);
    try std.testing.expectEqual(err_invalid_arg, abi.getCaps(&pwm, null));
}

test "an output the board does not carry is not_found on every op" {
    const pwm = bound();
    const missing = Ch{ .index = 2 };
    try std.testing.expectEqual(err_not_found, abi.open(&pwm, missing, 10, Polarity.active_high));
    try std.testing.expectEqual(err_not_found, abi.close(&pwm, missing));
    try std.testing.expectEqual(err_not_found, abi.start(&pwm, missing));
    try std.testing.expectEqual(err_not_found, abi.stop(&pwm, missing));
    try std.testing.expectEqual(err_not_found, abi.setPeriod(&pwm, missing, 10));
    try std.testing.expectEqual(err_not_found, abi.setDuty(&pwm, missing, 10));
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
}

test "a period of zero or above period_max is refused" {
    const pwm = bound();
    try std.testing.expectEqual(err_invalid_arg, abi.open(&pwm, ch0, 0, Polarity.active_high));
    try std.testing.expectEqual(err_out_of_range, abi.open(&pwm, ch0, 1_000_001, Polarity.active_high));
    try std.testing.expectEqual(err_out_of_range, abi.setPeriod(&pwm, ch0, 1_000_001));
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
    try std.testing.expectEqual(ok, abi.setPeriod(&pwm, ch1, 1_000_000));
    try std.testing.expectEqual(@as(u32, 1_000_000), fake.last_value);
}

test "polarity: unenumerated is invalid_arg, absent active-low is not_supported" {
    var pwm = bound();
    try std.testing.expectEqual(err_invalid_arg, abi.open(&pwm, ch0, 10, Polarity.none));
    try std.testing.expectEqual(err_invalid_arg, abi.open(&pwm, ch0, 10, Polarity.count));
    pwm.caps.has_active_low = false;
    try std.testing.expectEqual(err_not_supported, abi.open(&pwm, ch0, 10, Polarity.active_low));
    try std.testing.expectEqual(ok, abi.open(&pwm, ch0, 10, Polarity.active_high));
    try std.testing.expectEqual(Polarity.active_high, fake.last_pol);
}

test "duty is inclusive of full scale and refused above it" {
    const pwm = bound();
    try std.testing.expectEqual(ok, abi.setDuty(&pwm, ch0, Duty.full));
    try std.testing.expectEqual(Duty.full, fake.last_value);
    try std.testing.expectEqual(ok, abi.setDuty(&pwm, ch0, 0));
    try std.testing.expectEqual(err_out_of_range, abi.setDuty(&pwm, ch0, Duty.full + 1));
    try std.testing.expectEqual(@as(u32, 2), fake.calls);
}

test "backend errors pass through unchanged" {
    const pwm = bound();
    try std.testing.expectEqual(ok, abi.start(&pwm, ch0));
    try std.testing.expectEqual(ok, abi.stop(&pwm, ch0));
    try std.testing.expectEqual(ok, abi.close(&pwm, ch0));
    fake.op_err = err_backend;
    try std.testing.expectEqual(err_backend, abi.start(&pwm, ch1));
    try std.testing.expectEqual(err_backend, abi.open(&pwm, ch1, 10, Polarity.active_high));
    try std.testing.expectEqual(err_backend, abi.setDuty(&pwm, ch1, 100));
}

test "layouts match the header" {
    try std.testing.expectEqual(@as(usize, 1), @sizeOf(Ch));
    try std.testing.expectEqual(@as(usize, 12), @sizeOf(Caps));
    try std.testing.expectEqual(@as(usize, 1), @offsetOf(Caps, "counter_bits"));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(Caps, "period_max"));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(Caps, "has_active_low"));
    try std.testing.expectEqual(@as(usize, 7 * @sizeOf(usize)), @sizeOf(Iface));
    try std.testing.expectEqual(2 * @sizeOf(usize), @offsetOf(Pwm, "caps"));
    try std.testing.expectEqual(2 * @sizeOf(usize) + 12, @offsetOf(Pwm, "bound"));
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
    caps: Caps = .{ .channel_count = 2, .counter_bits = 32, .period_max = 1_000_000, .has_active_low = true },
    caps_err: u16 = ok,
    op_err: u16 = ok,
    calls: u32 = 0,
    last_pol: u8 = 0,
    last_value: u32 = 0,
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

fn fakeOpen(ctx: ?*anyopaque, _: Ch, period: u32, pol: u8) u16 {
    const s = state(ctx);
    s.calls += 1;
    s.last_value = period;
    s.last_pol = pol;
    return s.op_err;
}

fn fakeCh(ctx: ?*anyopaque, _: Ch) u16 {
    const s = state(ctx);
    s.calls += 1;
    return s.op_err;
}

fn fakeValue(ctx: ?*anyopaque, _: Ch, value: u32) u16 {
    const s = state(ctx);
    s.calls += 1;
    s.last_value = value;
    return s.op_err;
}

const fake_ops = Iface{
    .get_caps = fakeCaps,
    .open = fakeOpen,
    .close = fakeCh,
    .start = fakeCh,
    .stop = fakeCh,
    .set_period = fakeValue,
    .set_duty = fakeValue,
};

fn bound() Pwm {
    fake = .{};
    var pwm: Pwm = .{};
    std.debug.assert(abi.bind(&pwm, &fake_ops, &fake) == ok);
    return pwm;
}
