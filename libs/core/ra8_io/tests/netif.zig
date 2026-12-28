//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The ra8_io netif front end (RA8FW-318): validation and dispatch through
//! a bound backend vtable, against a fake backend.

const std = @import("std");
const io = @import("ra8_io");
const front = io.netif;
const Bus = front.Bus;
const Iface = front.Iface;

const err_invalid_arg: u16 = 0x103;
const err_no_data: u16 = 0x10A;

var errors_logged: u32 = 0;
var calls: u32 = 0;
var last_ctx: ?*anyopaque = null;
var last_frame: ?[*]const u8 = null;
var last_len: u16 = 0;
var last_out: ?[*]u8 = null;
var last_inout: ?*u16 = null;
var result: u16 = 0;

fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
    errors_logged += 1;
}

// The other units in the same archive need these to link; unused here.
fn ra8_log_set_byte_sink(_: ?io.log.ByteSink, _: ?*anyopaque) void {}
var fake_ctx: u8 = 7;

fn fakeSend(ctx: ?*anyopaque, fbuf: ?[*]const u8, len: u16) callconv(.c) u16 {
    calls += 1;
    last_ctx = ctx;
    last_frame = fbuf;
    last_len = len;
    return result;
}

fn fakePoll(ctx: ?*anyopaque, out: ?[*]u8, inout: ?*u16) callconv(.c) u16 {
    calls += 1;
    last_ctx = ctx;
    last_out = out;
    last_inout = inout;
    return result;
}

const fake_iface = Iface{ .send = fakeSend, .poll = fakePoll };
const no_send_iface = Iface{ .send = null, .poll = fakePoll };
const no_poll_iface = Iface{ .send = fakeSend, .poll = null };

const ra8_io_netif_send = io.netif.ra8_io_netif_send;
const ra8_io_netif_poll = io.netif.ra8_io_netif_poll;

const frame = [_]u8{ 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x11 };

test "send: NULL handle is refused" {
    installTestHooks();
    errors_logged = 0;
    try std.testing.expectEqual(front.err_null_ptr, ra8_io_netif_send(null, &frame, frame.len));
    try std.testing.expectEqual(@as(u32, 0), errors_logged);
}

test "send: unbound handle is refused" {
    installTestHooks();
    var netif: Bus = .{ .iface = null, .ctx = null };
    try std.testing.expectEqual(front.err_not_initialized, ra8_io_netif_send(&netif, &frame, frame.len));
}

test "send: dispatches with the backend context" {
    installTestHooks();
    var netif: Bus = .{ .iface = &fake_iface, .ctx = &fake_ctx };
    calls = 0;
    result = 0;
    last_frame = null;
    last_len = 0;
    try std.testing.expectEqual(front.ok, ra8_io_netif_send(&netif, &frame, frame.len));
    try std.testing.expectEqual(@as(u32, 1), calls);
    try std.testing.expectEqual(@as(?*anyopaque, &fake_ctx), last_ctx);
    try std.testing.expectEqual(@as(?[*]const u8, &frame), last_frame);
    try std.testing.expectEqual(@as(u16, frame.len), last_len);
}

test "send: the transport's verdict passes through" {
    installTestHooks();
    var netif: Bus = .{ .iface = &fake_iface, .ctx = &fake_ctx };
    calls = 0;
    result = err_no_data;
    try std.testing.expectEqual(err_no_data, ra8_io_netif_send(&netif, &frame, frame.len));
}

test "send: a malformed backend is reported once" {
    installTestHooks();
    var netif: Bus = .{ .iface = &no_send_iface, .ctx = &fake_ctx };
    errors_logged = 0;
    try std.testing.expectEqual(front.err_null_ptr, ra8_io_netif_send(&netif, &frame, frame.len));
    try std.testing.expectEqual(@as(u32, 1), errors_logged);
}

test "poll: dispatches with the backend context and passes the verdict through" {
    installTestHooks();
    var netif: Bus = .{ .iface = &fake_iface, .ctx = &fake_ctx };
    var buf: [16]u8 = undefined;
    var len: u16 = @sizeOf(@TypeOf(buf));
    calls = 0;
    result = err_no_data;
    last_out = null;
    last_inout = null;
    try std.testing.expectEqual(err_no_data, ra8_io_netif_poll(&netif, &buf, &len));
    try std.testing.expectEqual(@as(u32, 1), calls);
    try std.testing.expectEqual(@as(?*anyopaque, &fake_ctx), last_ctx);
    try std.testing.expectEqual(@as(?[*]u8, &buf), last_out);
    try std.testing.expectEqual(@as(?*u16, &len), last_inout);
}

test "poll: a malformed backend is reported once" {
    installTestHooks();
    var netif: Bus = .{ .iface = &no_poll_iface, .ctx = &fake_ctx };
    var len: u16 = 16;
    errors_logged = 0;
    try std.testing.expectEqual(front.err_null_ptr, ra8_io_netif_poll(&netif, null, &len));
    try std.testing.expectEqual(@as(u32, 1), errors_logged);
}

test "poll: NULL handle is refused" {
    installTestHooks();
    try std.testing.expectEqual(front.err_null_ptr, ra8_io_netif_poll(null, null, null));
}

test "invalid_arg shares the generic range" {
    installTestHooks();
    try std.testing.expectEqual(err_invalid_arg, @as(u16, 0x103));
}

fn installTestHooks() void {
    io.hooks.log.emit_error = ra8_log_emit_error;
    io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
}
