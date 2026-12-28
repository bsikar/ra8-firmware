//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ABI of the ra8_io netif front end (RA8FW-318):
//! validate the handle, then dispatch through the bound backend vtable.
//! The vtable shape is the one the backend units pin against
//! src/ra8_io_netif_internal.

const io_hooks = @import("io_hooks.zig");
const tag = "ra8_io_netif";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok: u16 = 0;
pub const err_null_ptr: u16 = 0x504;
pub const err_not_initialized: u16 = 0x10F;

/// The bound backend vtable (ra8_io_netif_internal); both rows mandatory
/// by contract, NULL-checked only for a malformed backend.
pub const Iface = extern struct {
    send: ?*const fn (ctx: ?*anyopaque, frame: ?[*]const u8, len: u16) callconv(.c) u16,
    poll: ?*const fn (ctx: ?*anyopaque, out_buf: ?[*]u8, inout_len: ?*u16) callconv(.c) u16,
};

/// The caller-allocated handle: a bound vtable plus its backend context.
pub const Bus = extern struct {
    iface: ?*const Iface = null,
    ctx: ?*anyopaque = null,
};

comptime {
    if (@sizeOf(Bus) != 2 * @sizeOf(usize)) @compileError("Bus must be two pointers");
}

fn ra8_log_emit_error(t: [*:0]const u8, m: [*:0]const u8) void {
    io_hooks.log.emit_error(t, m);
}

const Bound = struct {
    iface: *const Iface,
    ctx: ?*anyopaque,
};

/// The bound vtable and context, or the error the C front end returned for this handle.
fn vtable(netif: ?*const Bus) union(enum) { bound: Bound, err: u16 } {
    const n = netif orelse return .{ .err = err_null_ptr };
    const i = n.iface orelse return .{ .err = err_not_initialized };
    return .{ .bound = .{ .iface = i, .ctx = n.ctx } };
}

/// RA8_CHECK_NULL_PTR: log the missing piece once, report a null pointer.
fn missing(message: [*:0]const u8) u16 {
    ra8_log_emit_error(tag, message);
    return err_null_ptr;
}

/// `ra8_io_netif_send`: hand one frame to the bound transport.
pub fn ra8_io_netif_send(netif: ?*const Bus, frame: ?[*]const u8, len: u16) u16 {
    const b = switch (vtable(netif)) {
        .bound => |b| b,
        .err => |e| return e,
    };
    const op = b.iface.send orelse return missing("backend send op missing");
    return op(b.ctx, frame, len);
}

/// `ra8_io_netif_poll`: pump the transport and drain at most one frame.
pub fn ra8_io_netif_poll(netif: ?*const Bus, out_buf: ?[*]u8, inout_len: ?*u16) u16 {
    const b = switch (vtable(netif)) {
        .bound => |b| b,
        .err => |e| return e,
    };
    const op = b.iface.poll orelse return missing("backend poll op missing");
    return op(b.ctx, out_buf, inout_len);
}
