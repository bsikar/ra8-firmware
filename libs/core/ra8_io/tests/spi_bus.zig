//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The ra8_io SPI bus front end (RA8FW-707): validation, dispatch through a
//! bound backend, and the as_ops bridge, against a fake backend vtable.

const std = @import("std");
const io = @import("ra8_io");
const front = io.spi_bus;
const Bus = front.Bus;
const Iface = front.Iface;

const err_busy: u16 = 0x10B;

var errors_logged: u32 = 0;
var calls: u32 = 0;
var last_channel: u8 = 0xFF;
var last_tx: u8 = 0;
var last_rx: ?*u8 = null;
var last_tx_buf: ?*const anyopaque = null;
var last_rx_buf: ?*anyopaque = null;
var last_len: u32 = 0;
var last_width: u8 = 0;
var last_baud: u32 = 0;
var last_pclk: u32 = 0;
var result: u16 = 0;

fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {
    errors_logged += 1;
}

// The other units in the same archive need these to link; unused here.
fn ra8_log_set_byte_sink(_: ?io.log.ByteSink, _: ?*anyopaque) void {}
const ra8_io_spi_bus_xfer8 = io.spi_bus.ra8_io_spi_bus_xfer8;
const ra8_io_spi_bus_write_read = io.spi_bus.ra8_io_spi_bus_write_read;
const ra8_io_spi_bus_set_clock = io.spi_bus.ra8_io_spi_bus_set_clock;
const ra8_io_spi_bus_as_ops = io.spi_bus.ra8_io_spi_bus_as_ops;

var backend_ctx: ?*anyopaque = null;

fn fakeXfer8(ctx: ?*anyopaque, tx: u8, rx: ?*u8) callconv(.c) u16 {
    calls += 1;
    backend_ctx = ctx;
    last_tx = tx;
    last_rx = rx;
    return result;
}

fn fakeWriteRead(ctx: ?*anyopaque, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, width: u8) callconv(.c) u16 {
    calls += 1;
    backend_ctx = ctx;
    last_tx_buf = tx;
    last_rx_buf = rx;
    last_len = len;
    last_width = width;
    return result;
}

fn fakeSetClock(ctx: ?*anyopaque, baud_hz: u32, pclk_hz: u32) callconv(.c) u16 {
    calls += 1;
    backend_ctx = ctx;
    last_baud = baud_hz;
    last_pclk = pclk_hz;
    return result;
}

const full = Iface{ .xfer8 = &fakeXfer8, .write_read = &fakeWriteRead, .set_clock = &fakeSetClock };
const empty = Iface{ .xfer8 = null, .write_read = null, .set_clock = null };
const cookie: *anyopaque = @ptrFromInt(0x1234);

fn reset() void {
    errors_logged = 0;
    calls = 0;
    backend_ctx = null;
    result = 0;
}

test "a null bus is a null pointer on every entry point, unlogged" {
    installTestHooks();
    reset();
    var ops: front.Ops = undefined;
    try std.testing.expectEqual(front.err_null_ptr, ra8_io_spi_bus_xfer8(null, 0, null));
    try std.testing.expectEqual(front.err_null_ptr, ra8_io_spi_bus_write_read(null, null, null, 0, 7));
    try std.testing.expectEqual(front.err_null_ptr, ra8_io_spi_bus_set_clock(null, 1, 2));
    try std.testing.expectEqual(front.err_null_ptr, ra8_io_spi_bus_as_ops(null, &ops));
    try std.testing.expectEqual(@as(u32, 0), errors_logged);
}

test "an unbound bus reports not initialized on every entry point" {
    installTestHooks();
    reset();
    const b = Bus{ .iface = null, .ctx = cookie };
    var ops: front.Ops = undefined;
    try std.testing.expectEqual(front.err_not_initialized, ra8_io_spi_bus_xfer8(&b, 0, null));
    try std.testing.expectEqual(front.err_not_initialized, ra8_io_spi_bus_write_read(&b, null, null, 0, 7));
    try std.testing.expectEqual(front.err_not_initialized, ra8_io_spi_bus_set_clock(&b, 1, 2));
    try std.testing.expectEqual(front.err_not_initialized, ra8_io_spi_bus_as_ops(&b, &ops));
    try std.testing.expectEqual(@as(u32, 0), calls);
}

test "a missing backend op logs once and reports a null pointer" {
    installTestHooks();
    reset();
    const b = Bus{ .iface = &empty, .ctx = cookie };
    try std.testing.expectEqual(front.err_null_ptr, ra8_io_spi_bus_xfer8(&b, 0, null));
    try std.testing.expectEqual(front.err_null_ptr, ra8_io_spi_bus_write_read(&b, null, null, 0, 7));
    try std.testing.expectEqual(front.err_null_ptr, ra8_io_spi_bus_set_clock(&b, 1, 2));
    try std.testing.expectEqual(@as(u32, 3), errors_logged);
}

test "xfer8 hands ctx, byte and rx pointer to the backend" {
    installTestHooks();
    reset();
    const b = Bus{ .iface = &full, .ctx = cookie };
    var rx: u8 = 0;
    try std.testing.expectEqual(front.ok, ra8_io_spi_bus_xfer8(&b, 0xA5, &rx));
    try std.testing.expectEqual(@as(u32, 1), calls);
    try std.testing.expectEqual(@as(?*anyopaque, cookie), backend_ctx);
    try std.testing.expectEqual(@as(u8, 0xA5), last_tx);
    try std.testing.expectEqual(@as(?*u8, &rx), last_rx);
}

test "write_read and set_clock forward every argument" {
    installTestHooks();
    reset();
    const b = Bus{ .iface = &full, .ctx = cookie };
    var tx = [_]u8{ 1, 2, 3 };
    var rx = [_]u8{ 0, 0, 0 };
    try std.testing.expectEqual(front.ok, ra8_io_spi_bus_write_read(&b, &tx, &rx, 3, 15));
    try std.testing.expectEqual(@as(?*const anyopaque, &tx), last_tx_buf);
    try std.testing.expectEqual(@as(?*anyopaque, &rx), last_rx_buf);
    try std.testing.expectEqual(@as(u32, 3), last_len);
    try std.testing.expectEqual(@as(u8, 15), last_width);
    try std.testing.expectEqual(front.ok, ra8_io_spi_bus_set_clock(&b, 1_000_000, 100_000_000));
    try std.testing.expectEqual(@as(u32, 1_000_000), last_baud);
    try std.testing.expectEqual(@as(u32, 100_000_000), last_pclk);
    try std.testing.expectEqual(@as(?*anyopaque, cookie), backend_ctx);
}

test "a backend error passes straight back" {
    installTestHooks();
    reset();
    result = err_busy;
    const b = Bus{ .iface = &full, .ctx = cookie };
    try std.testing.expectEqual(err_busy, ra8_io_spi_bus_xfer8(&b, 0, null));
    try std.testing.expectEqual(err_busy, ra8_io_spi_bus_write_read(&b, null, null, 1, 7));
    try std.testing.expectEqual(err_busy, ra8_io_spi_bus_set_clock(&b, 1, 2));
}

test "as_ops rejects a null out, then bridges xfer8 through the bus" {
    installTestHooks();
    reset();
    const b = Bus{ .iface = &full, .ctx = cookie };
    try std.testing.expectEqual(front.err_null_ptr, ra8_io_spi_bus_as_ops(&b, null));
    try std.testing.expectEqual(@as(u32, 1), errors_logged);
    var ops = front.Ops{ .xfer8 = null, .ctx = null };
    try std.testing.expectEqual(front.ok, ra8_io_spi_bus_as_ops(&b, &ops));
    try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(@constCast(&b))), ops.ctx);
    var rx: u8 = 0;
    try std.testing.expectEqual(front.ok, ops.xfer8.?(ops.ctx, 0x3C, &rx));
    try std.testing.expectEqual(@as(?*anyopaque, cookie), backend_ctx);
    try std.testing.expectEqual(@as(u8, 0x3C), last_tx);
    try std.testing.expectEqual(front.err_null_ptr, ops.xfer8.?(null, 0, null));
    try std.testing.expectEqual(@as(u32, 2), errors_logged);
}

fn installTestHooks() void {
    io.hooks.log.emit_error = ra8_log_emit_error;
    io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
}
