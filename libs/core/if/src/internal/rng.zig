//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig interface facade for `fw_rng`: the `fw_rng` facade exported to C.
//!
//! Everything chip-specific lives behind `fw_rng_iface_t`, so what is left
//! here is small on purpose: reject a malformed request, refuse an unbound
//! handle, and call the binding. The one thing this membrane cannot verify is
//! the fill contract itself (fresh bytes, buffer untouched on error); the
//! header states it as a contract, and the tests pin that the membrane does
//! not write to the buffer on its own account.

const std = @import("std");
const core = @import("root.zig");

const Err = core.Err;

/// `fw_rng_iface_t`: the two ops a chip binding fills.
pub const Iface = extern struct {
    fill: ?*const fn (?*anyopaque, ?[*]u8, usize) callconv(.c) Err,
    ready: ?*const fn (?*anyopaque, ?*bool) callconv(.c) Err,
};

/// `fw_rng_t`: the caller-owned binding handle.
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
