//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ABI of the ra8_io SPI bus front end (RA8FW-707):
//! validate the bus, then dispatch through the bound backend vtable. Replaces
//! ra8_io_spi_bus, which is deleted. The vtable shape is the one the spi_b
//! unit pins against src/ra8_io_spi_bus_internal.

const io_err = @import("err.zig");
const io_log = @import("log.zig");

const spib = @import("ra8_io_types.zig").spi;

pub const Iface = spib.Iface;
pub const Bus = spib.Bus;

const tag = "ra8_io_spi_bus";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok: u16 = io_err.ok;
pub const err_not_initialized: u16 = io_err.not_initialized;
pub const err_null_ptr: u16 = io_err.null_ptr;

pub const Ops = @import("ra8_io_types.zig").spi.BusOps;

/// The bound vtable, or the error the C front end returned for this bus.
fn vtable(bus: ?*const Bus) union(enum) { bound: struct { bus: *const Bus, iface: *const Iface }, err: u16 } {
    const b = bus orelse return .{ .err = err_null_ptr };
    const i = b.iface orelse return .{ .err = err_not_initialized };
    return .{ .bound = .{ .bus = b, .iface = i } };
}

/// RA8_CHECK_NULL_PTR: log the missing piece once, report a null pointer.
fn missing(message: []const u8) u16 {
    io_log.emitError(tag, message);
    return err_null_ptr;
}

pub fn ra8_io_spi_bus_xfer8(bus: ?*const Bus, tx: u8, rx: ?*u8) u16 {
    const b = switch (vtable(bus)) {
        .bound => |b| b,
        .err => |e| return e,
    };
    const op = b.iface.xfer8 orelse return missing("backend xfer8 op missing");
    return op(b.bus.ctx, tx, rx);
}

pub fn ra8_io_spi_bus_write_read(bus: ?*const Bus, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, width: u8) u16 {
    const b = switch (vtable(bus)) {
        .bound => |b| b,
        .err => |e| return e,
    };
    const op = b.iface.write_read orelse return missing("backend write_read op missing");
    return op(b.bus.ctx, tx, rx, len, width);
}

pub fn ra8_io_spi_bus_set_clock(bus: ?*const Bus, baud_hz: u32, pclk_hz: u32) u16 {
    const b = switch (vtable(bus)) {
        .bound => |b| b,
        .err => |e| return e,
    };
    const op = b.iface.set_clock orelse return missing("backend set_clock op missing");
    return op(b.bus.ctx, baud_hz, pclk_hz);
}

/// The trampoline as_ops installs: ctx is the bound bus itself.
fn opsXfer8(ctx: ?*anyopaque, tx: u8, rx: ?*u8) u16 {
    const bus: *const Bus = @ptrCast(@alignCast(ctx orelse return missing("ctx (spi bus) must not be nullptr")));
    return ra8_io_spi_bus_xfer8(bus, tx, rx);
}

pub fn ra8_io_spi_bus_as_ops(bus: ?*const Bus, out: ?*Ops) u16 {
    const b = switch (vtable(bus)) {
        .bound => |b| b,
        .err => |e| return e,
    };
    const o = out orelse return missing("out must not be nullptr");
    o.xfer8 = &opsXfer8;
    o.ctx = @ptrCast(@constCast(b.bus));
    return ok;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // The ra8_io SPI bus front end (RA8FW-707): validation, dispatch through a
    // bound backend, and the as_ops bridge, against a fake backend vtable.

    const std = @import("std");
    const io = @import("test_root.zig");
    const front = io.spi_bus;
    const ut_Bus = front.Bus;
    const ut_Iface = front.Iface;

    const err_busy: u16 = io_err.would_block;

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

    fn ut_ra8_log_emit_error(_: []const u8, _: []const u8) void {
        errors_logged += 1;
    }

    // The other units in the same archive need these to link; unused here.
    fn ra8_log_set_byte_sink(_: ?io.log.ByteSink, _: ?*anyopaque) void {}
    const ut_ra8_io_spi_bus_xfer8 = io.spi_bus.ra8_io_spi_bus_xfer8;
    const ut_ra8_io_spi_bus_write_read = io.spi_bus.ra8_io_spi_bus_write_read;
    const ut_ra8_io_spi_bus_set_clock = io.spi_bus.ra8_io_spi_bus_set_clock;
    const ut_ra8_io_spi_bus_as_ops = io.spi_bus.ra8_io_spi_bus_as_ops;

    var backend_ctx: ?*anyopaque = null;

    fn fakeXfer8(ctx: ?*anyopaque, tx: u8, rx: ?*u8) u16 {
        calls += 1;
        backend_ctx = ctx;
        last_tx = tx;
        last_rx = rx;
        return result;
    }

    fn fakeWriteRead(ctx: ?*anyopaque, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, width: u8) u16 {
        calls += 1;
        backend_ctx = ctx;
        last_tx_buf = tx;
        last_rx_buf = rx;
        last_len = len;
        last_width = width;
        return result;
    }

    fn fakeSetClock(ctx: ?*anyopaque, baud_hz: u32, pclk_hz: u32) u16 {
        calls += 1;
        backend_ctx = ctx;
        last_baud = baud_hz;
        last_pclk = pclk_hz;
        return result;
    }

    const full = ut_Iface{ .xfer8 = &fakeXfer8, .write_read = &fakeWriteRead, .set_clock = &fakeSetClock };
    const empty = ut_Iface{ .xfer8 = null, .write_read = null, .set_clock = null };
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
        try std.testing.expectEqual(front.err_null_ptr, ut_ra8_io_spi_bus_xfer8(null, 0, null));
        try std.testing.expectEqual(front.err_null_ptr, ut_ra8_io_spi_bus_write_read(null, null, null, 0, 7));
        try std.testing.expectEqual(front.err_null_ptr, ut_ra8_io_spi_bus_set_clock(null, 1, 2));
        try std.testing.expectEqual(front.err_null_ptr, ut_ra8_io_spi_bus_as_ops(null, &ops));
        try std.testing.expectEqual(@as(u32, 0), errors_logged);
    }

    test "an unbound bus reports not initialized on every entry point" {
        installTestHooks();
        reset();
        const b = ut_Bus{ .iface = null, .ctx = cookie };
        var ops: front.Ops = undefined;
        try std.testing.expectEqual(front.err_not_initialized, ut_ra8_io_spi_bus_xfer8(&b, 0, null));
        try std.testing.expectEqual(front.err_not_initialized, ut_ra8_io_spi_bus_write_read(&b, null, null, 0, 7));
        try std.testing.expectEqual(front.err_not_initialized, ut_ra8_io_spi_bus_set_clock(&b, 1, 2));
        try std.testing.expectEqual(front.err_not_initialized, ut_ra8_io_spi_bus_as_ops(&b, &ops));
        try std.testing.expectEqual(@as(u32, 0), calls);
    }

    test "a missing backend op logs once and reports a null pointer" {
        installTestHooks();
        reset();
        const b = ut_Bus{ .iface = &empty, .ctx = cookie };
        try std.testing.expectEqual(front.err_null_ptr, ut_ra8_io_spi_bus_xfer8(&b, 0, null));
        try std.testing.expectEqual(front.err_null_ptr, ut_ra8_io_spi_bus_write_read(&b, null, null, 0, 7));
        try std.testing.expectEqual(front.err_null_ptr, ut_ra8_io_spi_bus_set_clock(&b, 1, 2));
        try std.testing.expectEqual(@as(u32, 3), errors_logged);
    }

    test "xfer8 hands ctx, byte and rx pointer to the backend" {
        installTestHooks();
        reset();
        const b = ut_Bus{ .iface = &full, .ctx = cookie };
        var rx: u8 = 0;
        try std.testing.expectEqual(front.ok, ut_ra8_io_spi_bus_xfer8(&b, 0xA5, &rx));
        try std.testing.expectEqual(@as(u32, 1), calls);
        try std.testing.expectEqual(@as(?*anyopaque, cookie), backend_ctx);
        try std.testing.expectEqual(@as(u8, 0xA5), last_tx);
        try std.testing.expectEqual(@as(?*u8, &rx), last_rx);
    }

    test "write_read and set_clock forward every argument" {
        installTestHooks();
        reset();
        const b = ut_Bus{ .iface = &full, .ctx = cookie };
        var tx = [_]u8{ 1, 2, 3 };
        var rx = [_]u8{ 0, 0, 0 };
        try std.testing.expectEqual(front.ok, ut_ra8_io_spi_bus_write_read(&b, &tx, &rx, 3, 15));
        try std.testing.expectEqual(@as(?*const anyopaque, &tx), last_tx_buf);
        try std.testing.expectEqual(@as(?*anyopaque, &rx), last_rx_buf);
        try std.testing.expectEqual(@as(u32, 3), last_len);
        try std.testing.expectEqual(@as(u8, 15), last_width);
        try std.testing.expectEqual(front.ok, ut_ra8_io_spi_bus_set_clock(&b, 1_000_000, 100_000_000));
        try std.testing.expectEqual(@as(u32, 1_000_000), last_baud);
        try std.testing.expectEqual(@as(u32, 100_000_000), last_pclk);
        try std.testing.expectEqual(@as(?*anyopaque, cookie), backend_ctx);
    }

    test "a backend error passes straight back" {
        installTestHooks();
        reset();
        result = err_busy;
        const b = ut_Bus{ .iface = &full, .ctx = cookie };
        try std.testing.expectEqual(err_busy, ut_ra8_io_spi_bus_xfer8(&b, 0, null));
        try std.testing.expectEqual(err_busy, ut_ra8_io_spi_bus_write_read(&b, null, null, 1, 7));
        try std.testing.expectEqual(err_busy, ut_ra8_io_spi_bus_set_clock(&b, 1, 2));
    }

    test "as_ops rejects a null out, then bridges xfer8 through the bus" {
        installTestHooks();
        reset();
        const b = ut_Bus{ .iface = &full, .ctx = cookie };
        try std.testing.expectEqual(front.err_null_ptr, ut_ra8_io_spi_bus_as_ops(&b, null));
        try std.testing.expectEqual(@as(u32, 1), errors_logged);
        var ops = front.Ops{ .xfer8 = null, .ctx = null };
        try std.testing.expectEqual(front.ok, ut_ra8_io_spi_bus_as_ops(&b, &ops));
        try std.testing.expectEqual(@as(?*anyopaque, @ptrCast(@constCast(&b))), ops.ctx);
        var rx: u8 = 0;
        try std.testing.expectEqual(front.ok, ops.xfer8.?(ops.ctx, 0x3C, &rx));
        try std.testing.expectEqual(@as(?*anyopaque, cookie), backend_ctx);
        try std.testing.expectEqual(@as(u8, 0x3C), last_tx);
        try std.testing.expectEqual(front.err_null_ptr, ops.xfer8.?(null, 0, null));
        try std.testing.expectEqual(@as(u32, 2), errors_logged);
    }

    fn installTestHooks() void {
        io.hooks.log.emit_error = ut_ra8_log_emit_error;
        io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
    }
};

pub const xfer8 = ra8_io_spi_bus_xfer8;
pub const writeRead = ra8_io_spi_bus_write_read;
pub const setClock = ra8_io_spi_bus_set_clock;
pub const asOps = ra8_io_spi_bus_as_ops;
