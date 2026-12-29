//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig interface facade for `fw_rng`: the `fw_rng` facade exported to C.
//!
//! Everything chip-specific lives behind `fw_rng_iface`, so what is left
//! here is small on purpose: reject a malformed request, refuse an unbound
//! handle, and call the binding. The one thing this membrane cannot verify is
//! the fill contract itself (fresh bytes, buffer untouched on error); the
//! header states it as a contract, and the tests pin that the membrane does
//! not write to the buffer on its own account.

const std = @import("std");
const core = @import("root.zig");

const Err = core.Err;

/// The two ops a chip binding fills.
pub const Iface = extern struct {
    fill: ?*const fn (?*anyopaque, ?[*]u8, usize) Err,
    ready: ?*const fn (?*anyopaque, ?*bool) Err,
};

/// The caller-owned binding handle.
pub const Rng = extern struct {
    iface: ?*const Iface = null,
    ctx: ?*anyopaque = null,
    bound: bool = false,
};

// The header pins the handle to a plain C bool; it is load-bearing for the
// layout above.
comptime {
    std.debug.assert(@sizeOf(bool) == 1);
}

const Resolved = union(enum) {
    ok: struct { handle: *const Rng, ops: *const Iface },
    err: Err,
};

/// Common entry guard: bound handle and intact vtable.
fn resolve(rng: ?*const Rng) Resolved {
    const handle = rng orelse return .{ .err = core.err_invalid_arg };
    if (!handle.bound) return .{ .err = core.err_not_initialized };
    const ops = handle.iface orelse return .{ .err = core.err_invalid_state };
    return .{ .ok = .{ .handle = handle, .ops = ops } };
}

pub fn bind(rng: ?*Rng, iface: ?*const Iface, ctx: ?*anyopaque) Err {
    const handle = rng orelse return core.err_invalid_arg;
    const ops = iface orelse return core.err_invalid_arg;
    // A NULL op is a malformed binding, not a declined capability: a binding
    // that always serves still answers ready, so both entries are required.
    if (ops.fill == null or ops.ready == null) {
        return core.err_invalid_arg;
    }
    handle.iface = ops;
    handle.ctx = ctx;
    handle.bound = true;
    return core.ok;
}

pub fn bytes(rng: ?*const Rng, out: ?[*]u8, len: usize) Err {
    // A zero-byte fill asks for nothing; it is satisfied without waking the
    // entropy source, and `out` may be NULL because nothing is written.
    if (len == 0) return core.ok;
    const buffer = out orelse return core.err_invalid_arg;

    const r = switch (resolve(rng)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.fill orelse return core.err_invalid_state;
    return op(r.handle.ctx, buffer, len);
}

pub fn ready(rng: ?*const Rng, out_ready: ?*bool) Err {
    const out = out_ready orelse return core.err_invalid_arg;
    out.* = false;

    const r = switch (resolve(rng)) {
        .ok => |v| v,
        .err => |e| return e,
    };
    const op = r.ops.ready orelse return core.err_invalid_state;

    var ready_val = false;
    const err = op(r.handle.ctx, &ready_val);
    if (err != core.ok) return err;
    out.* = ready_val;
    return core.ok;
}

test "bind rejects a null handle, a null ops struct or an incomplete ops struct" {
    var rng: Rng = .{};
    try std.testing.expectEqual(err_invalid_arg, abi.bind(null, &fake_ops, null));
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&rng, null, null));
    try std.testing.expect(!rng.bound);

    const no_fill = Iface{ .fill = null, .ready = fakeReady };
    const no_ready = Iface{ .fill = fakeFill, .ready = null };
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&rng, &no_fill, null));
    try std.testing.expectEqual(err_invalid_arg, abi.bind(&rng, &no_ready, null));
    try std.testing.expect(!rng.bound);
}

test "an unbound handle refuses bytes and ready" {
    const rng: Rng = .{};
    var byte: u8 = 0;
    try std.testing.expectEqual(
        err_not_initialized,
        abi.bytes(&rng, @as([*]u8, @ptrCast(&byte)), 1),
    );
    var is_ready = true;
    try std.testing.expectEqual(err_not_initialized, abi.ready(&rng, &is_ready));
    try std.testing.expect(!is_ready);
}

test "a zero-byte fill is a no-op that does not wake the binding" {
    var rng = bound();
    try std.testing.expectEqual(ok, abi.bytes(&rng, null, 0));
    try std.testing.expectEqual(ok, abi.bytes(&rng, undefined, 0));
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
}

test "a null buffer with a nonzero length is refused before the binding" {
    var rng = bound();
    try std.testing.expectEqual(err_invalid_arg, abi.bytes(&rng, null, 16));
    try std.testing.expectEqual(@as(u32, 0), fake.calls);
}

test "bytes carries the request through and the binding fills every byte" {
    var rng = bound();
    var buffer: [16]u8 = @splat(0);
    try std.testing.expectEqual(ok, abi.bytes(&rng, &buffer, buffer.len));
    try std.testing.expectEqual(@as(u32, 1), fake.calls);
    try std.testing.expectEqual(@as(usize, 16), fake.last_len);
    for (buffer) |byte| try std.testing.expectEqual(@as(u8, 0xA5), byte);
}

test "a binding failure comes back as its own error and the membrane never writes" {
    var rng = bound();
    fake.fill_err = err_busy;
    var buffer: [8]u8 = @splat(0x5A);
    try std.testing.expectEqual(err_busy, abi.bytes(&rng, &buffer, buffer.len));
    for (buffer) |byte| try std.testing.expectEqual(@as(u8, 0x5A), byte);
}

test "ready reports the binding's answer and clears out_ready first" {
    var rng = bound();
    var is_ready = true;
    try std.testing.expectEqual(ok, abi.ready(&rng, &is_ready));
    try std.testing.expect(is_ready);

    fake.ready_answer = false;
    try std.testing.expectEqual(ok, abi.ready(&rng, &is_ready));
    try std.testing.expect(!is_ready);

    fake.ready_err = err_busy;
    is_ready = true;
    try std.testing.expectEqual(err_busy, abi.ready(&rng, &is_ready));
    try std.testing.expect(!is_ready);

    try std.testing.expectEqual(err_invalid_arg, abi.ready(&rng, null));
}

const abi = @This();

const ok = core.ok;
const err_invalid_arg = core.err_invalid_arg;
const err_not_initialized = core.err_not_initialized;
const err_busy = core.err_busy;

/// What the fake binding was asked, so a vector can assert on it.
const Fake = struct {
    fill_err: u16 = ok,
    ready_err: u16 = ok,
    ready_answer: bool = true,
    pattern: u8 = 0xA5,
    last_len: usize = 0,
    calls: u32 = 0,
};

var fake: Fake = .{};

fn fakeFill(ctx: ?*anyopaque, out: ?[*]u8, len: usize) u16 {
    const state: *Fake = @ptrCast(@alignCast(ctx.?));
    state.calls += 1;
    state.last_len = len;
    if (state.fill_err != ok) return state.fill_err;
    if (out) |buf| {
        var i: usize = 0;
        while (i < len) : (i += 1) buf[i] = state.pattern;
    }
    return ok;
}

fn fakeReady(ctx: ?*anyopaque, out_ready: ?*bool) u16 {
    const state: *Fake = @ptrCast(@alignCast(ctx.?));
    state.calls += 1;
    if (state.ready_err != ok) return state.ready_err;
    out_ready.?.* = state.ready_answer;
    return ok;
}

const fake_ops = Iface{ .fill = fakeFill, .ready = fakeReady };

fn bound() Rng {
    fake = .{};
    var rng: Rng = .{};
    std.debug.assert(abi.bind(&rng, &fake_ops, &fake) == ok);
    return rng;
}
