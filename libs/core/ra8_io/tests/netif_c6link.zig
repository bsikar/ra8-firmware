//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The ra8_io netif ESP32-C6 backend (RA8FW-318): the bind helper, the rx
//! staging sink, and the pump-then-drain poll, against a fake fw_c6link.

const std = @import("std");
const io = @import("ra8_io");
const front = io.netif;
const backend = io.netif_c6link;
const Bus = front.Bus;
const Ctx = backend.Ctx;

const err_no_data: u16 = 0x10A;
const err_invalid_size: u16 = 0x105;
const err_invalid_arg: u16 = 0x103;
const err_null_ptr: u16 = 0x504;

var errors_logged: u32 = 0;
var pump_calls: u32 = 0;
var send_calls: u32 = 0;
var send_result: u16 = 0;
var last_send_frame: ?[*]const u8 = null;
var last_send_len: u16 = 0;
var last_send_link: ?*anyopaque = null;
var staged_this_pump: u32 = 0;

fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
    errors_logged += 1;
}

// The other units in the same archive need these to link; unused here.
fn ra8_log_set_byte_sink(_: ?io.log.ByteSink, _: ?*anyopaque) void {}
fn fw_c6link_eth_send(link: ?*anyopaque, frame: ?[*]const u8, len: u16) u16 {
    send_calls += 1;
    last_send_link = link;
    last_send_frame = frame;
    last_send_len = len;
    return send_result;
}

fn fw_c6link_poll(link: ?*anyopaque, max_transactions: u16, stats: ?*anyopaque) u16 {
    _ = stats;
    _ = max_transactions;
    pump_calls += 1;
    // The fake pump delivers one frame per transaction, like the real one
    // runs the rx sink inside the pump.
    if (staged_this_pump > 0) {
        staged_this_pump -= 1;
        const f = [_]u8{ 0xAB, 0xCD, 0xEF };
        _ = link;
        backend.ra8_io_netif_c6link_rx_sink(@as(?*anyopaque, @ptrCast(&ctx)), &f, f.len);
    }
    return 0;
}

const ra8_io_netif_bind_c6link = io.netif_c6link.ra8_io_netif_bind_c6link;
const ra8_io_netif_send = io.netif.ra8_io_netif_send;
const ra8_io_netif_poll = io.netif.ra8_io_netif_poll;

var fake_link: u8 = 9;

var ctx: Ctx = undefined;
var netif: Bus = undefined;
var ring: [2 * backend.slot_bytes]u8 = undefined;

fn bind() void {
    pump_calls = 0;
    send_calls = 0;
    send_result = 0;
    staged_this_pump = 0;
    ctx = undefined;
    @memset(&ring, 0);
    _ = ra8_io_netif_bind_c6link(&netif, &ctx, @ptrCast(&fake_link), &ring, ring.len);
}

test "bind refuses NULLs and an undersized ring" {
    installTestHooks();
    var n: Bus = .{ .iface = null, .ctx = null };
    var c: Ctx = undefined;
    try std.testing.expectEqual(err_null_ptr, ra8_io_netif_bind_c6link(null, &c, null, &ring, ring.len));
    try std.testing.expectEqual(err_null_ptr, ra8_io_netif_bind_c6link(&n, null, null, &ring, ring.len));
    try std.testing.expectEqual(err_null_ptr, ra8_io_netif_bind_c6link(&n, &c, null, null, ring.len));
    errors_logged = 0;
    try std.testing.expectEqual(err_invalid_arg, ra8_io_netif_bind_c6link(&n, &c, null, &ring, backend.slot_bytes - 1));
    try std.testing.expectEqual(@as(u32, 1), errors_logged);
}

test "bind resets the ring state and dispatches" {
    installTestHooks();
    bind();
    try std.testing.expectEqual(@as(u16, 2), ctx.slots);
    try std.testing.expectEqual(@as(u16, 0), ctx.count);
    try std.testing.expectEqual(@as(?*anyopaque, &ctx), netif.ctx);

    send_calls = 0;
    last_send_link = null;
    last_send_len = 0;
    const frame = [_]u8{ 0x01, 0x02 };
    try std.testing.expectEqual(front.ok, ra8_io_netif_send(&netif, &frame, frame.len));
    try std.testing.expectEqual(@as(u32, 1), send_calls);
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(&fake_link)), last_send_link);
    try std.testing.expectEqual(@as(u16, 2), last_send_len);
}

test "poll pumps the link once, then drains staged frames FIFO" {
    installTestHooks();
    bind();
    staged_this_pump = 2; // the fake pump stages a frame per transaction

    var buf: [16]u8 = undefined;
    var len: u16 = @sizeOf(@TypeOf(buf));
    try std.testing.expectEqual(front.ok, ra8_io_netif_poll(&netif, &buf, &len));
    try std.testing.expectEqual(@as(u32, 1), pump_calls);
    try std.testing.expectEqual(@as(u16, 3), len);
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0xAB, 0xCD, 0xEF }, buf[0..len]);

    try std.testing.expectEqual(front.ok, ra8_io_netif_poll(&netif, &buf, &len));
    try std.testing.expectEqual(@as(u32, 2), pump_calls);
    try std.testing.expectEqualSlices(u8, &[_]u8{ 0xAB, 0xCD, 0xEF }, buf[0..len]);
}

test "poll with nothing staged answers no_data" {
    installTestHooks();
    bind();
    var len: u16 = 16;
    try std.testing.expectEqual(err_no_data, ra8_io_netif_poll(&netif, null, &len));
    try std.testing.expectEqual(@as(u32, 1), pump_calls);
}

test "a frame larger than the caller buffer stays staged" {
    installTestHooks();
    bind();
    const f = [_]u8{ 0x11, 0x11, 0x11, 0x11, 0x11 };
    backend.ra8_io_netif_c6link_rx_sink(&ctx, &f, f.len);

    var small: [3]u8 = undefined;
    var len: u16 = @sizeOf(@TypeOf(small));
    try std.testing.expectEqual(err_invalid_size, ra8_io_netif_poll(&netif, &small, &len));
    try std.testing.expectEqual(@as(u16, 1), ctx.count);

    len = 16;
    var big: [16]u8 = undefined;
    try std.testing.expectEqual(front.ok, ra8_io_netif_poll(&netif, &big, &len));
    try std.testing.expectEqual(@as(u16, 5), len);
    try std.testing.expectEqual(@as(u16, 0), ctx.count);
}

test "a full ring counts drops and never blocks the pump" {
    installTestHooks();
    bind();
    const f = [_]u8{ 0x22, 0x33 };
    backend.ra8_io_netif_c6link_rx_sink(&ctx, &f, f.len);
    backend.ra8_io_netif_c6link_rx_sink(&ctx, &f, f.len);
    try std.testing.expectEqual(@as(u16, 2), ctx.count);
    backend.ra8_io_netif_c6link_rx_sink(&ctx, &f, f.len);
    try std.testing.expectEqual(@as(u16, 2), ctx.count);
    try std.testing.expectEqual(@as(u16, 1), ctx.dropped);
    // The pump still runs: the sink refused, not the transport.
    staged_this_pump = 1;
    var buf: [16]u8 = undefined;
    var len: u16 = @sizeOf(@TypeOf(buf));
    try std.testing.expectEqual(front.ok, ra8_io_netif_poll(&netif, &buf, &len));
    try std.testing.expectEqual(@as(u16, 2), ctx.dropped);
}

test "the sink refuses malformed frames" {
    installTestHooks();
    bind();
    const f = [_]u8{0x44};
    backend.ra8_io_netif_c6link_rx_sink(&ctx, null, 4);
    backend.ra8_io_netif_c6link_rx_sink(&ctx, &f, 0);
    backend.ra8_io_netif_c6link_rx_sink(&ctx, &f, 1600);
    try std.testing.expectEqual(@as(u16, 0), ctx.count);
    try std.testing.expectEqual(@as(u16, 0), ctx.dropped);
}

test "a NULL link skips the pump but still drains" {
    installTestHooks();
    var n: Bus = .{ .iface = null, .ctx = null };
    var c: Ctx = undefined;
    _ = ra8_io_netif_bind_c6link(&n, &c, null, &ring, ring.len);
    const f = [_]u8{ 0x55, 0x66 };
    backend.ra8_io_netif_c6link_rx_sink(&c, &f, f.len);
    pump_calls = 0;
    var buf: [16]u8 = undefined;
    var len: u16 = @sizeOf(@TypeOf(buf));
    try std.testing.expectEqual(front.ok, ra8_io_netif_poll(&n, &buf, &len));
    try std.testing.expectEqual(@as(u32, 0), pump_calls);
    try std.testing.expectEqual(@as(u16, 2), len);
}

test "poll rejects corrupted oversized staged frame length and rx_sink ignores null ring" {
    installTestHooks();
    bind();
    const f = [_]u8{ 0x77, 0x88 };
    backend.ra8_io_netif_c6link_rx_sink(&ctx, &f, f.len);
    // Corrupt stored length prefix past max_payload.
    std.mem.writeInt(u16, ring[0..2], 2000, .little);
    var buf: [32]u8 = undefined;
    var len: u16 = 2048;
    try std.testing.expectEqual(err_invalid_size, ra8_io_netif_poll(&netif, &buf, &len));

    var bad_ctx = Ctx{ .link = null, .ring = null, .slots = 2, .head = 0, .count = 0, .dropped = 0 };
    backend.ra8_io_netif_c6link_rx_sink(&bad_ctx, &f, f.len);
    try std.testing.expectEqual(@as(u16, 0), bad_ctx.count);
}

fn installTestHooks() void {
    io.hooks.log.emit_error = ra8_log_emit_error;
    io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
    io.hooks.c6link.eth_send = fw_c6link_eth_send;
    io.hooks.c6link.poll = fw_c6link_poll;
}
