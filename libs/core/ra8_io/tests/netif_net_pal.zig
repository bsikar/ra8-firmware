//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The ra8_io netif ESWM backend (RA8FW-318): the bind helper and the thin
//! trampolines, against a fake ra8_net_pal frame mover.

const std = @import("std");
const io = @import("ra8_io");
const front = io.netif;
const backend = io.netif_net_pal;
const Bus = front.Bus;

const err_invalid_state: u16 = 0x101;
const err_no_data: u16 = 0x10A;

var errors_logged: u32 = 0;
var pal_calls: u32 = 0;
var pal_result: u16 = 0;
var last_frame: ?[*]const u8 = null;
var last_len: u16 = 0;
var last_out: ?[*]u8 = null;
var last_inout: ?*u16 = null;

fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
    errors_logged += 1;
}

// The other units in the same archive need these to link; unused here.
fn ra8_log_set_byte_sink(_: ?io.log.ByteSink, _: ?*anyopaque) void {}
fn ra8_net_pal_send_frame(fbuf: ?[*]const u8, len: u16) u16 {
    pal_calls += 1;
    last_frame = fbuf;
    last_len = len;
    return pal_result;
}

fn ra8_net_pal_recv_frame(out_buf: ?[*]u8, inout_len: ?*u16) u16 {
    pal_calls += 1;
    last_out = out_buf;
    last_inout = inout_len;
    return pal_result;
}

const ra8_io_netif_bind_net_pal = io.netif_net_pal.ra8_io_netif_bind_net_pal;
const ra8_io_netif_send = io.netif.ra8_io_netif_send;
const ra8_io_netif_poll = io.netif.ra8_io_netif_poll;

const frame = [_]u8{ 0x01, 0x02, 0x03, 0x04 };

test "bind: NULL handle is refused once" {
    installTestHooks();
    errors_logged = 0;
    try std.testing.expectEqual(@as(u16, 0x504), ra8_io_netif_bind_net_pal(null));
    try std.testing.expectEqual(@as(u32, 1), errors_logged);
}

test "bind leaves the backend context NULL and routes to the PAL" {
    installTestHooks();
    var netif: Bus = .{ .iface = null, .ctx = undefined };
    try std.testing.expectEqual(front.ok, ra8_io_netif_bind_net_pal(&netif));
    try std.testing.expect(netif.iface != null);
    try std.testing.expectEqual(@as(?*anyopaque, null), netif.ctx);

    pal_calls = 0;
    pal_result = 0;
    last_frame = null;
    last_len = 0;
    try std.testing.expectEqual(front.ok, ra8_io_netif_send(&netif, &frame, frame.len));
    try std.testing.expectEqual(@as(u32, 1), pal_calls);
    try std.testing.expectEqual(@as(?[*]const u8, &frame), last_frame);
    try std.testing.expectEqual(@as(u16, frame.len), last_len);

    var buf: [16]u8 = undefined;
    var len: u16 = @sizeOf(@TypeOf(buf));
    try std.testing.expectEqual(front.ok, ra8_io_netif_poll(&netif, &buf, &len));
    try std.testing.expectEqual(@as(u32, 2), pal_calls);
    try std.testing.expectEqual(@as(?[*]u8, &buf), last_out);
    try std.testing.expectEqual(@as(?*u16, &len), last_inout);
}

test "the PAL's verdict passes through both directions" {
    installTestHooks();
    var netif: Bus = .{ .iface = null, .ctx = undefined };
    try std.testing.expectEqual(front.ok, ra8_io_netif_bind_net_pal(&netif));

    pal_result = @intCast(err_no_data);
    try std.testing.expectEqual(err_no_data, ra8_io_netif_poll(&netif, null, null));

    pal_result = @intCast(err_invalid_state);
    try std.testing.expectEqual(err_invalid_state, ra8_io_netif_send(&netif, &frame, frame.len));
}

test "an unbound handle is refused" {
    installTestHooks();
    var netif: Bus = .{ .iface = null, .ctx = null };
    try std.testing.expectEqual(front.err_not_initialized, ra8_io_netif_send(&netif, &frame, frame.len));
}

fn installTestHooks() void {
    io.hooks.log.emit_error = ra8_log_emit_error;
    io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
    io.hooks.net_pal.send_frame = ra8_net_pal_send_frame;
    io.hooks.net_pal.recv_frame = ra8_net_pal_recv_frame;
}
