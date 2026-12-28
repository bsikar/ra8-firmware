//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ESWM Ethernet backend of the ra8_io netif facade (RA8FW-318): thin
//! trampolines to the ra8_net_pal singleton frame mover (unmodified).
//! There is exactly one ESWM MAC, so the backend binds no context: ctx is
//! NULL and every call goes straight to the PAL, whose own validation and
//! error codes pass through.

const io_hooks = @import("io_hooks.zig");
const front = @import("ra8_io_netif.zig");

pub const Iface = front.Iface;
pub const Bus = front.Bus;

const tag = "ra8_io_netif_net_pal";

fn ra8_log_emit_error(t: [*:0]const u8, m: [*:0]const u8) void {
    io_hooks.log.emit_error(t, m);
}
fn ra8_net_pal_send_frame(frame: ?[*]const u8, len: u16) u16 {
    return io_hooks.net_pal.send_frame(frame, len);
}
fn ra8_net_pal_recv_frame(out_buf: ?[*]u8, inout_len: ?*u16) u16 {
    return io_hooks.net_pal.recv_frame(out_buf, inout_len);
}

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
pub fn ra8_io_netif_bind_net_pal(netif: ?*Bus) u16 {
    const n = netif orelse return missing("netif must not be nullptr");
    n.iface = &net_pal_iface;
    n.ctx = null;
    return front.ok;
}
