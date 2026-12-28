//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ra8_io_stream_uart_init and its bound write/flush against fake ra8_sci,
//! ra8_log and ra8_io_stream entry points (RA8FW-699).

const std = @import("std");
const io = @import("ra8_io");
const uart = io.stream_uart;
const Stream = io.log.Stream;
const Iface = io.stream_ram.Iface;

const err_busy: u16 = 0x10B;

var errors_logged: u32 = 0;
var bound_iface: ?*const Iface = null;
var bound_ctx: ?*anyopaque = null;
var sci_status: u16 = 0;
var sci_channel: u8 = 0xFF;
var sci_len: u32 = 0;
var flushed_channel: u8 = 0xFF;

fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
    errors_logged += 1;
}

fn ra8_sci_write_polling(channel: u8, _: [*]const u8, len: u32) u16 {
    sci_channel = channel;
    sci_len = len;
    return sci_status;
}

fn ra8_sci_flush(channel: u8) u16 {
    flushed_channel = channel;
    return sci_status;
}

// The log unit in the same archive needs these to link; unused here.
fn ra8_log_set_byte_sink(_: ?io.log.ByteSink, _: ?*anyopaque) void {}

const ra8_io_stream_uart_init = io.stream_uart.ra8_io_stream_uart_init;

fn reset() void {
    errors_logged = 0;
    bound_iface = null;
    bound_ctx = null;
    sci_status = uart.ok;
    sci_channel = 0xFF;
    sci_len = 0;
    flushed_channel = 0xFF;
}

/// Reads back what the real ra8_io_stream_bind stored in the handle.
fn capture(s: *const Stream) void {
    bound_iface = @ptrCast(@alignCast(s.iface));
    bound_ctx = s.ctx;
}

test "init rejects each null argument and logs once per call" {
    installTestHooks();
    reset();
    var s = Stream{ .iface = null, .ctx = null };
    var st: uart.State = undefined;
    try std.testing.expectEqual(uart.err_null_ptr, ra8_io_stream_uart_init(null, &st, 2));
    try std.testing.expectEqual(uart.err_null_ptr, ra8_io_stream_uart_init(&s, null, 2));
    capture(&s);
    try std.testing.expectEqual(@as(u32, 2), errors_logged);
    try std.testing.expect(bound_iface == null);
}

test "init records the channel and binds the uart vtable" {
    installTestHooks();
    reset();
    var s = Stream{ .iface = null, .ctx = null };
    var st: uart.State = undefined;
    try std.testing.expectEqual(uart.ok, ra8_io_stream_uart_init(&s, &st, 3));
    capture(&s);
    try std.testing.expectEqual(@as(u8, 3), st.channel);
    try std.testing.expect(bound_iface == &uart.iface);
    try std.testing.expect(bound_ctx == @as(?*anyopaque, &st));
}

test "write forwards to the SCI channel and publishes len" {
    installTestHooks();
    reset();
    var st = uart.State{ .channel = 4 };
    var n: u32 = 0;
    try std.testing.expectEqual(uart.ok, uart.iface.write.?(&st, "hey", 3, &n));
    try std.testing.expectEqual(@as(u8, 4), sci_channel);
    try std.testing.expectEqual(@as(u32, 3), sci_len);
    try std.testing.expectEqual(@as(u32, 3), n);
    try std.testing.expectEqual(uart.ok, uart.iface.write.?(&st, "x", 1, null));
}

test "a failed SCI write passes its error through and publishes nothing" {
    installTestHooks();
    reset();
    var st = uart.State{ .channel = 1 };
    sci_status = err_busy;
    var n: u32 = 77;
    try std.testing.expectEqual(err_busy, uart.iface.write.?(&st, "ab", 2, &n));
    try std.testing.expectEqual(@as(u32, 77), n);
}

test "write rejects a null context or buffer" {
    installTestHooks();
    reset();
    var st = uart.State{ .channel = 0 };
    try std.testing.expectEqual(uart.err_null_ptr, uart.iface.write.?(null, "a", 1, null));
    try std.testing.expectEqual(uart.err_null_ptr, uart.iface.write.?(&st, null, 1, null));
    try std.testing.expectEqual(@as(u32, 2), errors_logged);
    try std.testing.expectEqual(@as(u8, 0xFF), sci_channel);
}

test "flush forwards to the SCI channel and returns its status" {
    installTestHooks();
    reset();
    var st = uart.State{ .channel = 5 };
    try std.testing.expectEqual(uart.ok, uart.iface.flush.?(&st));
    try std.testing.expectEqual(@as(u8, 5), flushed_channel);
    sci_status = err_busy;
    try std.testing.expectEqual(err_busy, uart.iface.flush.?(&st));
}

test "flush rejects a null context" {
    installTestHooks();
    reset();
    try std.testing.expectEqual(uart.err_null_ptr, uart.iface.flush.?(null));
    try std.testing.expectEqual(@as(u32, 1), errors_logged);
    try std.testing.expectEqual(@as(u8, 0xFF), flushed_channel);
}

fn installTestHooks() void {
    io.hooks.log.emit_error = ra8_log_emit_error;
    io.hooks.uart.write_polling = ra8_sci_write_polling;
    io.hooks.uart.flush = ra8_sci_flush;
    io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
}
