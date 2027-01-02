//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_spi_bus_spi_b` (RA8FW-701): binds the SPI_B
//! peripheral (SPI0, SPI1) behind the ra8_io SPI bus vtable. Each trampoline
//! forwards to the unmodified ra8_spi_* driver with the channel carried in
//! ctx. Iface mirrors
//! struct ra8_io_spi_bus_iface (src/ra8_io_spi_bus_internal); the Zig front
//! end (ra8_io_spi_bus.zig, RA8FW-707) dispatches through it.

const io_hooks = @import("io_hooks.zig");
const io_err = @import("err.zig");
const io_log = @import("log.zig");
const tag = "ra8_io_spi_bus_spi_b";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok: u16 = io_err.ok;
pub const err_invalid_arg: u16 = io_err.invalid_arg;
pub const err_null_ptr: u16 = io_err.null_ptr;

/// ra8_spi_regs: ra8_spi_b_channel_count (SPI0 + SPI1).
pub const channel_count: u8 = 2;

const types = @import("ra8_io_types.zig").spi;
pub const Iface = types.Iface;
pub const Bus = types.Bus;

fn ra8_spi_xfer8(ch: u8, tx: u8, rx: ?*u8) u16 {
    return io_hooks.spi_b.xfer8(ch, tx, rx);
}
fn ra8_spi_write_read(ch: u8, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, width: u8) u16 {
    return io_hooks.spi_b.write_read(ch, tx, rx, len, width);
}
fn ra8_spi_set_clock(ch: u8, baud_hz: u32, pclka_hz: u32) u16 {
    return io_hooks.spi_b.set_clock(ch, baud_hz, pclka_hz);
}

/// The channel rides in ctx as an integer, as the C backend did.
pub fn channelOf(ctx: ?*anyopaque) u8 {
    return @truncate(@intFromPtr(ctx));
}

fn xfer8(ctx: ?*anyopaque, tx: u8, rx: ?*u8) u16 {
    return ra8_spi_xfer8(channelOf(ctx), tx, rx);
}

fn writeRead(ctx: ?*anyopaque, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, width: u8) u16 {
    return ra8_spi_write_read(channelOf(ctx), tx, rx, len, width);
}

fn setClock(ctx: ?*anyopaque, baud_hz: u32, pclk_hz: u32) u16 {
    return ra8_spi_set_clock(channelOf(ctx), baud_hz, pclk_hz);
}

pub const iface = Iface{ .xfer8 = &xfer8, .write_read = &writeRead, .set_clock = &setClock };

pub fn ra8_io_spi_bus_bind_spi_b(bus: ?*Bus, channel: u8) u16 {
    const b = bus orelse {
        io_log.emitError(tag, "bus must not be nullptr");
        return err_null_ptr;
    };
    if (channel >= channel_count) return err_invalid_arg;
    b.iface = &iface;
    b.ctx = @ptrFromInt(@as(usize, channel));
    return ok;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // ra8_io_spi_bus_bind_spi_b and its trampolines against fake ra8_spi_*
    // and ra8_log entry points (RA8FW-701).

    const std = @import("std");
    const io = @import("test_root.zig");
    const spib = io.spi_bus_spi_b;
    const ut_Bus = spib.Bus;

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

    fn ut_ra8_spi_xfer8(channel: u8, tx: u8, rx: ?*u8) u16 {
        calls += 1;
        last_channel = channel;
        last_tx = tx;
        last_rx = rx;
        return result;
    }

    fn ut_ra8_spi_write_read(channel: u8, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, width: u8) u16 {
        calls += 1;
        last_channel = channel;
        last_tx_buf = tx;
        last_rx_buf = rx;
        last_len = len;
        last_width = width;
        return result;
    }

    fn ut_ra8_spi_set_clock(channel: u8, baud_hz: u32, pclka_hz: u32) u16 {
        calls += 1;
        last_channel = channel;
        last_baud = baud_hz;
        last_pclk = pclka_hz;
        return result;
    }

    // The other units in the same archive need these to link; unused here.
    fn ra8_log_set_byte_sink(_: ?io.log.ByteSink, _: ?*anyopaque) void {}
    const ut_ra8_io_spi_bus_bind_spi_b = io.spi_bus_spi_b.ra8_io_spi_bus_bind_spi_b;

    fn reset() void {
        errors_logged = 0;
        calls = 0;
        last_channel = 0xFF;
        result = 0;
    }

    fn bound(channel: u8) !ut_Bus {
        var b = ut_Bus{ .iface = null, .ctx = null };
        try std.testing.expectEqual(spib.ok, ut_ra8_io_spi_bus_bind_spi_b(&b, channel));
        return b;
    }

    test "bind rejects a null bus and logs once" {
        installTestHooks();
        reset();
        try std.testing.expectEqual(spib.err_null_ptr, ut_ra8_io_spi_bus_bind_spi_b(null, 0));
        try std.testing.expectEqual(@as(u32, 1), errors_logged);
    }

    test "bind rejects channel 2 and up without touching the bus" {
        installTestHooks();
        reset();
        var b = ut_Bus{ .iface = null, .ctx = null };
        try std.testing.expectEqual(spib.err_invalid_arg, ut_ra8_io_spi_bus_bind_spi_b(&b, spib.channel_count));
        try std.testing.expectEqual(spib.err_invalid_arg, ut_ra8_io_spi_bus_bind_spi_b(&b, 0xFF));
        try std.testing.expect(b.iface == null and b.ctx == null);
        try std.testing.expectEqual(@as(u32, 0), errors_logged);
    }

    test "bind fills the vtable and packs the channel into ctx" {
        installTestHooks();
        reset();
        const b0 = try bound(0);
        const b1 = try bound(1);
        try std.testing.expect(b0.iface == &spib.iface);
        try std.testing.expectEqual(@as(u8, 0), spib.channelOf(b0.ctx));
        try std.testing.expectEqual(@as(u8, 1), spib.channelOf(b1.ctx));
    }

    test "xfer8 forwards channel, byte and rx pointer" {
        installTestHooks();
        reset();
        const b = try bound(1);
        var rx: u8 = 0;
        try std.testing.expectEqual(spib.ok, b.iface.?.xfer8.?(b.ctx, 0xA5, &rx));
        try std.testing.expectEqual(@as(u8, 1), last_channel);
        try std.testing.expectEqual(@as(u8, 0xA5), last_tx);
        try std.testing.expect(last_rx == &rx);
        _ = b.iface.?.xfer8.?(b.ctx, 0x5A, null);
        try std.testing.expect(last_rx == null);
    }

    test "write_read forwards buffers, length and frame width" {
        installTestHooks();
        reset();
        const b = try bound(0);
        var tx = [_]u8{ 1, 2, 3, 4 };
        var rx: [4]u8 = @splat(0);
        try std.testing.expectEqual(spib.ok, b.iface.?.write_read.?(b.ctx, &tx, &rx, 2, 15));
        try std.testing.expectEqual(@as(u8, 0), last_channel);
        try std.testing.expect(last_tx_buf == @as(?*const anyopaque, &tx));
        try std.testing.expect(last_rx_buf == @as(?*anyopaque, &rx));
        try std.testing.expectEqual(@as(u32, 2), last_len);
        try std.testing.expectEqual(@as(u8, 15), last_width);
    }

    test "set_clock forwards baud and pclk" {
        installTestHooks();
        reset();
        const b = try bound(1);
        try std.testing.expectEqual(spib.ok, b.iface.?.set_clock.?(b.ctx, 4_000_000, 120_000_000));
        try std.testing.expectEqual(@as(u8, 1), last_channel);
        try std.testing.expectEqual(@as(u32, 4_000_000), last_baud);
        try std.testing.expectEqual(@as(u32, 120_000_000), last_pclk);
    }

    test "a driver error passes straight back through every trampoline" {
        installTestHooks();
        reset();
        const b = try bound(0);
        result = err_busy;
        try std.testing.expectEqual(err_busy, b.iface.?.xfer8.?(b.ctx, 0, null));
        try std.testing.expectEqual(err_busy, b.iface.?.write_read.?(b.ctx, null, null, 0, 7));
        try std.testing.expectEqual(err_busy, b.iface.?.set_clock.?(b.ctx, 1, 1));
        try std.testing.expectEqual(@as(u32, 3), calls);
    }

    fn installTestHooks() void {
        io.hooks.log.emit_error = ut_ra8_log_emit_error;
        io.hooks.spi_b.xfer8 = ut_ra8_spi_xfer8;
        io.hooks.spi_b.write_read = ut_ra8_spi_write_read;
        io.hooks.spi_b.set_clock = ut_ra8_spi_set_clock;
        io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
    }
};

pub const bind = ra8_io_spi_bus_bind_spi_b;
