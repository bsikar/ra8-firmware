//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ESWM Ethernet backend of the ra8_io netif facade (RA8FW-318): thin
//! trampolines to the ra8_net_pal singleton frame mover (unmodified).
//! There is exactly one ESWM MAC, so the backend binds no context: ctx is
//! NULL and every call goes straight to the PAL, whose own validation and
//! error codes pass through.

const builtin = @import("builtin");
const net_pal = @import("ra8_net_pal");
const front = @import("ra8_io_netif.zig");

pub const Iface = front.Iface;
pub const Bus = front.Bus;

const tag = "ra8_io_netif_net_pal";

extern fn ra8_log_emit_error(tag: [*:0]const u8, message: [*:0]const u8) void;
const test_net_pal_stubs = struct {
    extern fn ra8_net_pal_send_frame(frame: ?[*]const u8, len: u16) callconv(.c) u16;
    extern fn ra8_net_pal_recv_frame(out_buf: ?[*]u8, inout_len: ?*u16) callconv(.c) u16;
};
const ra8_net_pal_send_frame = if (builtin.is_test) test_net_pal_stubs.ra8_net_pal_send_frame else net_pal.abi.ra8_net_pal_send_frame;
const ra8_net_pal_recv_frame = if (builtin.is_test) test_net_pal_stubs.ra8_net_pal_recv_frame else net_pal.abi.ra8_net_pal_recv_frame;

fn missing(message: [*:0]const u8) u16 {
    ra8_log_emit_error(tag, message);
    return front.err_null_ptr;
}

fn send(ctx: ?*anyopaque, frame: ?[*]const u8, len: u16) callconv(.c) u16 {
    _ = ctx;
    return ra8_net_pal_send_frame(frame, len);
}

fn poll(ctx: ?*anyopaque, out_buf: ?[*]u8, inout_len: ?*u16) callconv(.c) u16 {
    _ = ctx;
    return ra8_net_pal_recv_frame(out_buf, inout_len);
}

const net_pal_iface = Iface{ .send = send, .poll = poll };

/// `ra8_io_netif_bind_net_pal`: bind the ESWM singleton into a handle.
pub export fn ra8_io_netif_bind_net_pal(netif: ?*Bus) u16 {
    const n = netif orelse return missing("netif must not be nullptr");
    n.iface = &net_pal_iface;
    n.ctx = null;
    return front.ok;
}
