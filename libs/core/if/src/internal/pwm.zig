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

/// `fw_pwm_duty_t` scale: 65536 is exactly 100%, so the range is inclusive.
pub const Duty = struct {
    pub const full: u32 = 65536;
};

/// `fw_pwm_polarity_t`, `uint8_t`-backed as the header declares it.
pub const Polarity = struct {
    pub const none: u8 = 0;
    pub const active_high: u8 = 1;
    pub const active_low: u8 = 2;
    pub const count: u8 = 3;
};

/// `fw_pwm_ch_t`: a zero-based board output.
pub const Ch = extern struct {
    index: u8 = 0,
};

/// `fw_pwm_caps_t`: what a backend reported at bind time.
pub const Caps = extern struct {
    channel_count: u8 = 0,
    counter_bits: u8 = 0,
    period_max: u32 = 0,
    has_active_low: bool = false,
};

/// `fw_pwm_iface_t`: the ops a chip-and-board binding fills.
pub const Iface = extern struct {
    get_caps: ?*const fn (?*anyopaque, ?*Caps) callconv(.c) Err,
    open: ?*const fn (?*anyopaque, Ch, u32, u8) callconv(.c) Err,
    close: ?*const fn (?*anyopaque, Ch) callconv(.c) Err,
    start: ?*const fn (?*anyopaque, Ch) callconv(.c) Err,
    stop: ?*const fn (?*anyopaque, Ch) callconv(.c) Err,
    set_period: ?*const fn (?*anyopaque, Ch, u32) callconv(.c) Err,
    set_duty: ?*const fn (?*anyopaque, Ch, u32) callconv(.c) Err,
};

/// `fw_pwm_t`: the caller-owned binding handle.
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
