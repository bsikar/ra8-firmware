//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_stream_usbcdc` (RA8FW-700): a write-only stream
//! backend that sends on a USB CDC bulk-IN endpoint through
//! ra8_usb_pal_ep_send.
//! The vtable is bound through ra8_io_stream_bind, in
//! ra8_io_stream.zig.

const io_hooks = @import("io_hooks.zig");
const log = @import("ra8_io_log.zig");
const io_stream = @import("ra8_io_stream.zig");
const ram = @import("ra8_io_stream_ram.zig");
const Stream = log.Stream;
const Iface = ram.Iface;

const tag = "ra8_io_stream_usbcdc";

pub const ok: u16 = 0;
pub const err_null_ptr: u16 = 0x504;

/// Largest single ra8_usb_pal_ep_send length (its len is a u16).
pub const max_chunk: u32 = 65535;

/// ::ra8_io_stream_usbcdc_state_t: the bulk-IN endpoint address.
pub const State = extern struct {
    ep_addr: u8,
};

fn ra8_log_emit_error(t: [*:0]const u8, m: [*:0]const u8) void {
    io_hooks.log.emit_error(t, m);
}
fn ra8_usb_pal_ep_send(ep_addr: u8, data: [*]const u8, len: u16) u16 {
    return io_hooks.usbcdc.ep_send(ep_addr, data, len);
}

fn nullPtr(message: [*:0]const u8) u16 {
    ra8_log_emit_error(tag, message);
    return err_null_ptr;
}

/// Sends in chunks of at most max_chunk. A send error publishes the bytes
/// already sent and returns that error; success publishes len.
fn usbcdcWrite(ctx: ?*anyopaque, buf: ?[*]const u8, len: u32, out_written: ?*u32) u16 {
    const raw = ctx orelse return nullPtr("ctx must not be nullptr");
    const src = buf orelse return nullPtr("buf must not be nullptr");
    const st: *const State = @ptrCast(raw);
    var done: u32 = 0;
    while (done < len) {
        const chunk = @min(len - done, max_chunk);
        const e = ra8_usb_pal_ep_send(st.ep_addr, src + done, @intCast(chunk));
        if (e != ok) {
            if (out_written) |out| out.* = done;
            return e;
        }
        done += chunk;
    }
    if (out_written) |out| out.* = len;
    return ok;
}

pub const iface = Iface{ .write = &usbcdcWrite, .flush = null };

pub fn ra8_io_stream_usbcdc_init(s: ?*Stream, state: ?*State, ep_addr: u8) u16 {
    const stream = s orelse return nullPtr("s must not be nullptr");
    const st = state orelse return nullPtr("state must not be nullptr");
    st.ep_addr = ep_addr;
    return io_stream.ra8_io_stream_bind(stream, &iface, st);
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // ra8_io_stream_usbcdc_init and its bound write against fake USB PAL,
    // ra8_log and ra8_io_stream entry points (RA8FW-700).

    const std = @import("std");
    const io = @import("test_root.zig");
    const cdc = io.stream_usbcdc;
    const ut_Stream = io.log.Stream;
    const ut_Iface = io.stream_ram.Iface;

    const err_busy: u16 = 0x10B;

    var errors_logged: u32 = 0;
    var bound_iface: ?*const ut_Iface = null;
    var bound_ctx: ?*anyopaque = null;
    var sends: u32 = 0;
    var fail_on_send: u32 = 0;
    var last_ep: u8 = 0xFF;
    var sent_lens: [4]u16 = .{ 0, 0, 0, 0 };
    var sent_ptrs: [4]usize = .{ 0, 0, 0, 0 };

    fn ut_ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
        errors_logged += 1;
    }

    fn ut_ra8_usb_pal_ep_send(ep_addr: u8, data: [*]const u8, len: u16) u16 {
        sends += 1;
        if (sends == fail_on_send) return err_busy;
        last_ep = ep_addr;
        if (sends <= sent_lens.len) {
            sent_lens[sends - 1] = len;
            sent_ptrs[sends - 1] = @intFromPtr(data);
        }
        return cdc.ok;
    }

    // The other units in the same archive need these to link; unused here.
    fn ra8_log_set_byte_sink(_: ?io.log.ByteSink, _: ?*anyopaque) void {}
    const ut_ra8_io_stream_usbcdc_init = io.stream_usbcdc.ra8_io_stream_usbcdc_init;

    fn reset() void {
        errors_logged = 0;
        bound_iface = null;
        bound_ctx = null;
        sends = 0;
        fail_on_send = 0;
        last_ep = 0xFF;
        sent_lens = .{ 0, 0, 0, 0 };
        sent_ptrs = .{ 0, 0, 0, 0 };
    }

    /// Reads back what the real ra8_io_stream_bind stored in the handle.
    fn capture(s: *const ut_Stream) void {
        bound_iface = @ptrCast(@alignCast(s.iface));
        bound_ctx = s.ctx;
    }

    var big: [cdc.max_chunk + 10]u8 = undefined;

    test "init rejects each null argument and logs once per call" {
        installTestHooks();
        reset();
        var s = ut_Stream{ .iface = null, .ctx = null };
        var st: cdc.State = undefined;
        try std.testing.expectEqual(cdc.err_null_ptr, ut_ra8_io_stream_usbcdc_init(null, &st, 0x81));
        try std.testing.expectEqual(cdc.err_null_ptr, ut_ra8_io_stream_usbcdc_init(&s, null, 0x81));
        capture(&s);
        try std.testing.expectEqual(@as(u32, 2), errors_logged);
        try std.testing.expect(bound_iface == null);
    }

    test "init records the endpoint and binds a write-only vtable" {
        installTestHooks();
        reset();
        var s = ut_Stream{ .iface = null, .ctx = null };
        var st: cdc.State = undefined;
        try std.testing.expectEqual(cdc.ok, ut_ra8_io_stream_usbcdc_init(&s, &st, 0x82));
        capture(&s);
        try std.testing.expectEqual(@as(u8, 0x82), st.ep_addr);
        try std.testing.expect(bound_iface == &cdc.iface);
        try std.testing.expect(bound_ctx == @as(?*anyopaque, &st));
        try std.testing.expect(cdc.iface.flush == null);
    }

    test "a short write is one send and publishes len" {
        installTestHooks();
        reset();
        var st = cdc.State{ .ep_addr = 0x81 };
        var n: u32 = 0;
        try std.testing.expectEqual(cdc.ok, cdc.iface.write.?(&st, "hello", 5, &n));
        try std.testing.expectEqual(@as(u32, 1), sends);
        try std.testing.expectEqual(@as(u8, 0x81), last_ep);
        try std.testing.expectEqual(@as(u16, 5), sent_lens[0]);
        try std.testing.expectEqual(@as(u32, 5), n);
    }

    test "a write past 65535 bytes splits into a full chunk and the rest" {
        installTestHooks();
        reset();
        var st = cdc.State{ .ep_addr = 0x81 };
        var n: u32 = 0;
        try std.testing.expectEqual(cdc.ok, cdc.iface.write.?(&st, &big, big.len, &n));
        try std.testing.expectEqual(@as(u32, 2), sends);
        try std.testing.expectEqual(@as(u16, 65535), sent_lens[0]);
        try std.testing.expectEqual(@as(u16, 10), sent_lens[1]);
        try std.testing.expectEqual(@intFromPtr(&big) + cdc.max_chunk, sent_ptrs[1]);
        try std.testing.expectEqual(@as(u32, big.len), n);
    }

    test "a failed second chunk publishes the bytes already sent" {
        installTestHooks();
        reset();
        var st = cdc.State{ .ep_addr = 0x81 };
        fail_on_send = 2;
        var n: u32 = 0;
        try std.testing.expectEqual(err_busy, cdc.iface.write.?(&st, &big, big.len, &n));
        try std.testing.expectEqual(cdc.max_chunk, n);
        fail_on_send = 3;
        try std.testing.expectEqual(err_busy, cdc.iface.write.?(&st, "a", 1, null));
    }

    test "a zero-length write sends nothing and publishes zero" {
        installTestHooks();
        reset();
        var st = cdc.State{ .ep_addr = 0x81 };
        var n: u32 = 9;
        try std.testing.expectEqual(cdc.ok, cdc.iface.write.?(&st, "", 0, &n));
        try std.testing.expectEqual(@as(u32, 0), sends);
        try std.testing.expectEqual(@as(u32, 0), n);
    }

    test "write rejects a null context or buffer" {
        installTestHooks();
        reset();
        var st = cdc.State{ .ep_addr = 0x81 };
        try std.testing.expectEqual(cdc.err_null_ptr, cdc.iface.write.?(null, "a", 1, null));
        try std.testing.expectEqual(cdc.err_null_ptr, cdc.iface.write.?(&st, null, 1, null));
        try std.testing.expectEqual(@as(u32, 2), errors_logged);
        try std.testing.expectEqual(@as(u32, 0), sends);
    }

    fn installTestHooks() void {
        io.hooks.log.emit_error = ut_ra8_log_emit_error;
        io.hooks.usbcdc.ep_send = ut_ra8_usb_pal_ep_send;
        io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
    }
};
