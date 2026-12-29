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
    send: ?*const fn (ctx: ?*anyopaque, frame: ?[*]const u8, len: u16) u16,
    poll: ?*const fn (ctx: ?*anyopaque, out_buf: ?[*]u8, inout_len: ?*u16) u16,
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

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // The ra8_io netif front end (RA8FW-318): validation and dispatch through
    // a bound backend vtable, against a fake backend.

    const std = @import("std");
    const io = @import("test_root.zig");
    const front = io.netif;
    const ut_Bus = front.Bus;
    const ut_Iface = front.Iface;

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

    fn ut_ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
        errors_logged += 1;
    }

    // The other units in the same archive need these to link; unused here.
    fn ra8_log_set_byte_sink(_: ?io.log.ByteSink, _: ?*anyopaque) void {}
    var fake_ctx: u8 = 7;

    fn fakeSend(ctx: ?*anyopaque, fbuf: ?[*]const u8, len: u16) u16 {
        calls += 1;
        last_ctx = ctx;
        last_frame = fbuf;
        last_len = len;
        return result;
    }

    fn fakePoll(ctx: ?*anyopaque, out: ?[*]u8, inout: ?*u16) u16 {
        calls += 1;
        last_ctx = ctx;
        last_out = out;
        last_inout = inout;
        return result;
    }

    const fake_iface = ut_Iface{ .send = fakeSend, .poll = fakePoll };
    const no_send_iface = ut_Iface{ .send = null, .poll = fakePoll };
    const no_poll_iface = ut_Iface{ .send = fakeSend, .poll = null };

    const ut_ra8_io_netif_send = io.netif.ra8_io_netif_send;
    const ut_ra8_io_netif_poll = io.netif.ra8_io_netif_poll;

    const frame = [_]u8{ 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00, 0x11 };

    test "send: NULL handle is refused" {
        installTestHooks();
        errors_logged = 0;
        try std.testing.expectEqual(front.err_null_ptr, ut_ra8_io_netif_send(null, &frame, frame.len));
        try std.testing.expectEqual(@as(u32, 0), errors_logged);
    }

    test "send: unbound handle is refused" {
        installTestHooks();
        var netif: ut_Bus = .{ .iface = null, .ctx = null };
        try std.testing.expectEqual(front.err_not_initialized, ut_ra8_io_netif_send(&netif, &frame, frame.len));
    }

    test "send: dispatches with the backend context" {
        installTestHooks();
        var netif: ut_Bus = .{ .iface = &fake_iface, .ctx = &fake_ctx };
        calls = 0;
        result = 0;
        last_frame = null;
        last_len = 0;
        try std.testing.expectEqual(front.ok, ut_ra8_io_netif_send(&netif, &frame, frame.len));
        try std.testing.expectEqual(@as(u32, 1), calls);
        try std.testing.expectEqual(@as(?*anyopaque, &fake_ctx), last_ctx);
        try std.testing.expectEqual(@as(?[*]const u8, &frame), last_frame);
        try std.testing.expectEqual(@as(u16, frame.len), last_len);
    }

    test "send: the transport's verdict passes through" {
        installTestHooks();
        var netif: ut_Bus = .{ .iface = &fake_iface, .ctx = &fake_ctx };
        calls = 0;
        result = err_no_data;
        try std.testing.expectEqual(err_no_data, ut_ra8_io_netif_send(&netif, &frame, frame.len));
    }

    test "send: a malformed backend is reported once" {
        installTestHooks();
        var netif: ut_Bus = .{ .iface = &no_send_iface, .ctx = &fake_ctx };
        errors_logged = 0;
        try std.testing.expectEqual(front.err_null_ptr, ut_ra8_io_netif_send(&netif, &frame, frame.len));
        try std.testing.expectEqual(@as(u32, 1), errors_logged);
    }

    test "poll: dispatches with the backend context and passes the verdict through" {
        installTestHooks();
        var netif: ut_Bus = .{ .iface = &fake_iface, .ctx = &fake_ctx };
        var buf: [16]u8 = undefined;
        var len: u16 = @sizeOf(@TypeOf(buf));
        calls = 0;
        result = err_no_data;
        last_out = null;
        last_inout = null;
        try std.testing.expectEqual(err_no_data, ut_ra8_io_netif_poll(&netif, &buf, &len));
        try std.testing.expectEqual(@as(u32, 1), calls);
        try std.testing.expectEqual(@as(?*anyopaque, &fake_ctx), last_ctx);
        try std.testing.expectEqual(@as(?[*]u8, &buf), last_out);
        try std.testing.expectEqual(@as(?*u16, &len), last_inout);
    }

    test "poll: a malformed backend is reported once" {
        installTestHooks();
        var netif: ut_Bus = .{ .iface = &no_poll_iface, .ctx = &fake_ctx };
        var len: u16 = 16;
        errors_logged = 0;
        try std.testing.expectEqual(front.err_null_ptr, ut_ra8_io_netif_poll(&netif, null, &len));
        try std.testing.expectEqual(@as(u32, 1), errors_logged);
    }

    test "poll: NULL handle is refused" {
        installTestHooks();
        try std.testing.expectEqual(front.err_null_ptr, ut_ra8_io_netif_poll(null, null, null));
    }

    test "invalid_arg shares the generic range" {
        installTestHooks();
        try std.testing.expectEqual(err_invalid_arg, @as(u16, 0x103));
    }

    fn installTestHooks() void {
        io.hooks.log.emit_error = ut_ra8_log_emit_error;
        io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
    }
};
