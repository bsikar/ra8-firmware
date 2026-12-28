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

/// `fw_timer_mode_t`, `uint8_t`-backed as the header declares it.
pub const Mode = struct {
    pub const none: u8 = 0;
    pub const free_run: u8 = 1;
    pub const one_shot: u8 = 2;
    pub const capture: u8 = 3;
    pub const count: u8 = 4;
};

/// `fw_timer_ch_t`: a zero-based board instance.
pub const Ch = extern struct {
    index: u8 = 0,
};

/// `fw_timer_caps_t`: what a backend reported at bind time.
pub const Caps = extern struct {
    channel_count: u8 = 0,
    counter_bits: u8 = 0,
    counter_max: u32 = 0,
    has_capture: bool = false,
    has_one_shot: bool = false,
};

/// `fw_timer_iface_t`: the ops a chip-and-board binding fills.
pub const Iface = extern struct {
    get_caps: ?*const fn (?*anyopaque, ?*Caps) callconv(.c) Err,
    open: ?*const fn (?*anyopaque, Ch, u8, u32) callconv(.c) Err,
    close: ?*const fn (?*anyopaque, Ch) callconv(.c) Err,
    start: ?*const fn (?*anyopaque, Ch) callconv(.c) Err,
    stop: ?*const fn (?*anyopaque, Ch) callconv(.c) Err,
    read: ?*const fn (?*anyopaque, Ch, ?*u32) callconv(.c) Err,
    set_period: ?*const fn (?*anyopaque, Ch, u32) callconv(.c) Err,
    capture_read: ?*const fn (?*anyopaque, Ch, ?*u32) callconv(.c) Err,
    /// Whether the count reached its period since the last call; clears it.
    take_wrap: ?*const fn (?*anyopaque, Ch, ?*bool) callconv(.c) Err,
};

/// `fw_timer_t`: the caller-owned binding handle.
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
    op: *const fn (?*anyopaque, Ch, ?*u32) callconv(.c) Err,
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
