//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ESP32-C6 backend of the ra8_io netif facade (RAFW-318): thin
//! trampolines to an open fw_c6link link (unmodified). The C6 delivers
//! received frames through the link's rx_cb, fixed at ::fw_c6link_open,
//! so the backend exports ra8_io_netif_c6link_rx_sink for the app to name
//! in its link config with this backend context as cb_ctx. The sink stages
//! frames into a caller-supplied ring; poll pumps one fw_c6link_poll
//! transaction (which runs the sink) and drains one staged frame.

const io_hooks = @import("io_hooks.zig");
const std = @import("std");
const front = @import("ra8_io_netif.zig");

pub const Iface = front.Iface;
pub const Bus = front.Bus;

const tag = "ra8_io_netif_c6link";

/// ra8_c6link_max_payload. The C6
/// never forwards a longer frame; the sink refuses one that claims more.
const max_payload: u16 = 1588;

/// One ring slot: a 2-byte little-endian length prefix, then the frame.
pub const slot_bytes: usize = @as(usize, max_payload) + 2;

/// ra8_err_t values this unit adds to the front end's (ra8_err).
pub const err_no_data: u16 = 0x10A;
pub const err_invalid_size: u16 = 0x105;
pub const err_invalid_arg: u16 = 0x103;

/// The caller-allocated backend context.
pub const Ctx = extern struct {
    link: ?*anyopaque,
    ring: ?[*]u8,
    slots: u16,
    head: u16,
    count: u16,
    dropped: u16,
};

fn ra8_log_emit_error(t: [*:0]const u8, m: [*:0]const u8) void {
    io_hooks.log.emit_error(t, m);
}
fn fw_c6link_eth_send(link: ?*anyopaque, frame: ?[*]const u8, len: u16) u16 {
    return io_hooks.c6link.eth_send(link, frame, len);
}
fn fw_c6link_poll(link: ?*anyopaque, max_transactions: u16, stats: ?*anyopaque) u16 {
    return io_hooks.c6link.poll(link, max_transactions, stats);
}

fn missing(message: [*:0]const u8) u16 {
    ra8_log_emit_error(tag, message);
    return front.err_null_ptr;
}

/// The link's rx sink: stage one frame, or count a drop on a full ring.
/// The co-processor send path has no back-pressure, so a full ring must
/// never block the pump.
pub fn ra8_io_netif_c6link_rx_sink(cb_ctx: ?*anyopaque, frame: ?[*]const u8, len: u16) void {
    const b: *Ctx = @ptrCast(@alignCast(cb_ctx orelse return));
    const f = frame orelse return;
    const ring = b.ring orelse return;
    if (len == 0 or len > max_payload or b.slots == 0) return;
    if (b.count >= b.slots) {
        b.dropped +|= 1;
        return;
    }
    const tail = (@as(usize, b.head) + @as(usize, b.count)) % b.slots;
    const slot = ring + tail * slot_bytes;
    std.mem.writeInt(u16, slot[0..2], len, .little);
    @memcpy(slot[2..][0..len], f[0..len]);
    b.count += 1;
}

fn send(ctx: ?*anyopaque, frame: ?[*]const u8, len: u16) u16 {
    const b: *Ctx = @ptrCast(@alignCast(ctx orelse return front.err_null_ptr));
    return fw_c6link_eth_send(b.link, frame, len);
}

fn poll(ctx: ?*anyopaque, out_buf: ?[*]u8, inout_len: ?*u16) u16 {
    const b: *Ctx = @ptrCast(@alignCast(ctx orelse return front.err_null_ptr));
    // Pump one transaction so the sink stages whatever arrived, then drain
    // the oldest staged frame. A NULL link (bound before open) skips the
    // pump; staged frames still drain.
    const poll_err: u16 = if (b.link != null) fw_c6link_poll(b.link, 1, null) else front.ok;
    if (b.count == 0) return if (poll_err != front.ok) poll_err else err_no_data;
    const ring = b.ring orelse return err_invalid_arg;
    if (b.slots == 0 or b.head >= b.slots) return err_invalid_arg;
    const cap = inout_len orelse return missing("inout_len must not be nullptr");
    const slot = ring + @as(usize, b.head) * slot_bytes;
    const flen = std.mem.readInt(u16, slot[0..2], .little);
    if (flen > max_payload) return err_invalid_size;
    if (cap.* < flen) return err_invalid_size;
    const dst = out_buf orelse return missing("out_buf must not be nullptr");
    @memcpy(dst[0..flen], slot[2..][0..flen]);
    cap.* = flen;
    b.head = @intCast((@as(usize, b.head) + 1) % b.slots);
    b.count -= 1;
    return front.ok;
}

const c6_iface = Iface{ .send = send, .poll = poll };

/// `ra8_io_netif_bind_c6link`: bind an open link into a handle.
pub fn ra8_io_netif_bind_c6link(
    netif: ?*Bus,
    backend: ?*Ctx,
    link: ?*anyopaque,
    ring: ?[*]u8,
    ring_bytes: u16,
) u16 {
    const n = netif orelse return missing("netif must not be nullptr");
    const b = backend orelse return missing("backend must not be nullptr");
    const r = ring orelse return missing("ring must not be nullptr");
    const slots = ring_bytes / @as(u16, @intCast(slot_bytes));
    if (slots == 0) {
        ra8_log_emit_error(tag, "ring_bytes smaller than one slot");
        return err_invalid_arg;
    }
    b.link = link;
    b.ring = r;
    b.slots = slots;
    b.head = 0;
    b.count = 0;
    b.dropped = 0;
    n.iface = &c6_iface;
    n.ctx = b;
    return front.ok;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // The ra8_io netif ESP32-C6 backend (RA8FW-318): the bind helper, the rx
    // staging sink, and the pump-then-drain poll, against a fake fw_c6link.

    const io = @import("test_root.zig");
    const ut_front = io.netif;
    const backend = io.netif_c6link;
    const ut_Bus = ut_front.Bus;
    const ut_Ctx = backend.Ctx;

    const ut_err_no_data: u16 = 0x10A;
    const ut_err_invalid_size: u16 = 0x105;
    const ut_err_invalid_arg: u16 = 0x103;
    const err_null_ptr: u16 = 0x504;

    var errors_logged: u32 = 0;
    var pump_calls: u32 = 0;
    var send_calls: u32 = 0;
    var send_result: u16 = 0;
    var last_send_frame: ?[*]const u8 = null;
    var last_send_len: u16 = 0;
    var last_send_link: ?*anyopaque = null;
    var staged_this_pump: u32 = 0;

    fn ut_ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
        errors_logged += 1;
    }

    // The other units in the same archive need these to link; unused here.
    fn ra8_log_set_byte_sink(_: ?io.log.ByteSink, _: ?*anyopaque) void {}
    fn ut_fw_c6link_eth_send(link: ?*anyopaque, frame: ?[*]const u8, len: u16) u16 {
        send_calls += 1;
        last_send_link = link;
        last_send_frame = frame;
        last_send_len = len;
        return send_result;
    }

    fn ut_fw_c6link_poll(link: ?*anyopaque, max_transactions: u16, stats: ?*anyopaque) u16 {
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

    const ut_ra8_io_netif_bind_c6link = io.netif_c6link.ra8_io_netif_bind_c6link;
    const ra8_io_netif_send = io.netif.ra8_io_netif_send;
    const ra8_io_netif_poll = io.netif.ra8_io_netif_poll;

    var fake_link: u8 = 9;

    var ctx: ut_Ctx = undefined;
    var netif: ut_Bus = undefined;
    var ring: [2 * backend.slot_bytes]u8 = undefined;

    fn bind() void {
        pump_calls = 0;
        send_calls = 0;
        send_result = 0;
        staged_this_pump = 0;
        ctx = undefined;
        @memset(&ring, 0);
        _ = ut_ra8_io_netif_bind_c6link(&netif, &ctx, @ptrCast(&fake_link), &ring, ring.len);
    }

    test "bind refuses NULLs and an undersized ring" {
        installTestHooks();
        var n: ut_Bus = .{ .iface = null, .ctx = null };
        var c: ut_Ctx = undefined;
        try std.testing.expectEqual(err_null_ptr, ut_ra8_io_netif_bind_c6link(null, &c, null, &ring, ring.len));
        try std.testing.expectEqual(err_null_ptr, ut_ra8_io_netif_bind_c6link(&n, null, null, &ring, ring.len));
        try std.testing.expectEqual(err_null_ptr, ut_ra8_io_netif_bind_c6link(&n, &c, null, null, ring.len));
        errors_logged = 0;
        try std.testing.expectEqual(ut_err_invalid_arg, ut_ra8_io_netif_bind_c6link(&n, &c, null, &ring, backend.slot_bytes - 1));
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
        try std.testing.expectEqual(ut_front.ok, ra8_io_netif_send(&netif, &frame, frame.len));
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
        try std.testing.expectEqual(ut_front.ok, ra8_io_netif_poll(&netif, &buf, &len));
        try std.testing.expectEqual(@as(u32, 1), pump_calls);
        try std.testing.expectEqual(@as(u16, 3), len);
        try std.testing.expectEqualSlices(u8, &[_]u8{ 0xAB, 0xCD, 0xEF }, buf[0..len]);

        try std.testing.expectEqual(ut_front.ok, ra8_io_netif_poll(&netif, &buf, &len));
        try std.testing.expectEqual(@as(u32, 2), pump_calls);
        try std.testing.expectEqualSlices(u8, &[_]u8{ 0xAB, 0xCD, 0xEF }, buf[0..len]);
    }

    test "poll with nothing staged answers no_data" {
        installTestHooks();
        bind();
        var len: u16 = 16;
        try std.testing.expectEqual(ut_err_no_data, ra8_io_netif_poll(&netif, null, &len));
        try std.testing.expectEqual(@as(u32, 1), pump_calls);
    }

    test "a frame larger than the caller buffer stays staged" {
        installTestHooks();
        bind();
        const f = [_]u8{ 0x11, 0x11, 0x11, 0x11, 0x11 };
        backend.ra8_io_netif_c6link_rx_sink(&ctx, &f, f.len);

        var small: [3]u8 = undefined;
        var len: u16 = @sizeOf(@TypeOf(small));
        try std.testing.expectEqual(ut_err_invalid_size, ra8_io_netif_poll(&netif, &small, &len));
        try std.testing.expectEqual(@as(u16, 1), ctx.count);

        len = 16;
        var big: [16]u8 = undefined;
        try std.testing.expectEqual(ut_front.ok, ra8_io_netif_poll(&netif, &big, &len));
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
        try std.testing.expectEqual(ut_front.ok, ra8_io_netif_poll(&netif, &buf, &len));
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
        var n: ut_Bus = .{ .iface = null, .ctx = null };
        var c: ut_Ctx = undefined;
        _ = ut_ra8_io_netif_bind_c6link(&n, &c, null, &ring, ring.len);
        const f = [_]u8{ 0x55, 0x66 };
        backend.ra8_io_netif_c6link_rx_sink(&c, &f, f.len);
        pump_calls = 0;
        var buf: [16]u8 = undefined;
        var len: u16 = @sizeOf(@TypeOf(buf));
        try std.testing.expectEqual(ut_front.ok, ra8_io_netif_poll(&n, &buf, &len));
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
        try std.testing.expectEqual(ut_err_invalid_size, ra8_io_netif_poll(&netif, &buf, &len));

        var bad_ctx = ut_Ctx{ .link = null, .ring = null, .slots = 2, .head = 0, .count = 0, .dropped = 0 };
        backend.ra8_io_netif_c6link_rx_sink(&bad_ctx, &f, f.len);
        try std.testing.expectEqual(@as(u16, 0), bad_ctx.count);
    }

    fn installTestHooks() void {
        io.hooks.log.emit_error = ut_ra8_log_emit_error;
        io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
        io.hooks.c6link.eth_send = ut_fw_c6link_eth_send;
        io.hooks.c6link.poll = ut_fw_c6link_poll;
    }
};
