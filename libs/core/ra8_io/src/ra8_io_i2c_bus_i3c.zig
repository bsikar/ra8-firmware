//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_i2c_bus_i3c` (RA8FW-711): binds the I3C
//! block's legacy-I2C mode behind the ra8_io I2C bus vtable. Each trampoline
//! forwards to the unmodified ra8_i3c_* data path with the channel carried in
//! ctx. Iface and Bus
//! are the RIIC unit's mirror of struct ra8_io_i2c_bus_iface, so the layout
//! is pinned in one place.

const io_hooks = @import("io_hooks.zig");
const io_err = @import("err.zig");
const io_log = @import("log.zig");
const riic = @import("ra8_io_types.zig").i2c;

const tag = "ra8_io_i2c_bus_i3c";

pub const ok = riic.ok;
pub const err_invalid_arg = riic.err_invalid_arg;
pub const err_null_ptr = riic.err_null_ptr;
pub const Iface = riic.Iface;
pub const Bus = riic.Bus;
pub const channelOf = riic.channelOf;

/// ra8_i3c_i2c_regs: ra8_i3c_i2c_channel_count (HUM Ch 40.1.1, p 2445).
pub const channel_count: u8 = 1;

fn ra8_i3c_write(ch: u8, addr: u8, data: ?[*]const u8, len: u32, restart: bool) u16 {
    return io_hooks.i3c.write(ch, addr, data, len, restart);
}
fn ra8_i3c_read(ch: u8, addr: u8, buf: ?[*]u8, len: u32, restart: bool) u16 {
    return io_hooks.i3c.read(ch, addr, buf, len, restart);
}
fn ra8_i3c_transfer(ch: u8, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) u16 {
    return io_hooks.i3c.transfer(ch, addr, wr, wr_len, rd, rd_len);
}

/// The facade's send_stop is the driver's restart inverted: a write that
/// keeps the bus ends in a repeated START instead of a STOP.
fn write(ctx: ?*anyopaque, addr: u8, data: ?[*]const u8, len: u32, send_stop: bool) u16 {
    return ra8_i3c_write(channelOf(ctx), addr, data, len, !send_stop);
}

/// A facade read always ends the transaction, so it never asks for a restart.
fn read(ctx: ?*anyopaque, addr: u8, data: ?[*]u8, len: u32) u16 {
    return ra8_i3c_read(channelOf(ctx), addr, data, len, false);
}

fn transfer(ctx: ?*anyopaque, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) u16 {
    return ra8_i3c_transfer(channelOf(ctx), addr, wr, wr_len, rd, rd_len);
}

pub const iface = Iface{ .write = &write, .read = &read, .transfer = &transfer };

pub fn ra8_io_i2c_bus_bind_i3c(bus: ?*Bus, channel: u8) u16 {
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
    // ra8_io_i2c_bus_bind_i3c and its trampolines against fake ra8_i3c_*
    // and ra8_log entry points (RA8FW-711).

    const std = @import("std");
    const io = @import("test_root.zig");
    const i3c = io.i2c_bus_i3c;
    const ut_Bus = i3c.Bus;

    const err_nack: u16 = io_err.exists;

    var errors_logged: u32 = 0;
    var calls: u32 = 0;
    var last_channel: u8 = 0xFF;
    var last_addr: u8 = 0;
    var last_wr: ?[*]const u8 = null;
    var last_wr_len: u32 = 0;
    var last_rd: ?[*]u8 = null;
    var last_rd_len: u32 = 0;
    var last_restart: bool = false;
    var result: u16 = 0;

    fn ut_ra8_log_emit_error(_: []const u8, _: []const u8) void {
        errors_logged += 1;
    }

    fn ut_ra8_i3c_write(channel: u8, addr: u8, data: ?[*]const u8, len: u32, restart: bool) u16 {
        calls += 1;
        last_channel = channel;
        last_addr = addr;
        last_wr = data;
        last_wr_len = len;
        last_restart = restart;
        return result;
    }

    fn ut_ra8_i3c_read(channel: u8, addr: u8, data: ?[*]u8, len: u32, restart: bool) u16 {
        calls += 1;
        last_channel = channel;
        last_addr = addr;
        last_rd = data;
        last_rd_len = len;
        last_restart = restart;
        return result;
    }

    fn ut_ra8_i3c_transfer(channel: u8, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) u16 {
        calls += 1;
        last_channel = channel;
        last_addr = addr;
        last_wr = wr;
        last_wr_len = wr_len;
        last_rd = rd;
        last_rd_len = rd_len;
        return result;
    }

    // The other units in the same archive need these to link; unused here.
    fn ra8_log_set_byte_sink(_: ?io.log.ByteSink, _: ?*anyopaque) void {}
    const ut_ra8_io_i2c_bus_bind_i3c = io.i2c_bus_i3c.ra8_io_i2c_bus_bind_i3c;

    fn reset() void {
        errors_logged = 0;
        calls = 0;
        last_channel = 0xFF;
        result = 0;
    }

    fn bound(channel: u8) !ut_Bus {
        var b = ut_Bus{ .iface = null, .ctx = null };
        try std.testing.expectEqual(i3c.ok, ut_ra8_io_i2c_bus_bind_i3c(&b, channel));
        return b;
    }

    test "bind rejects a null bus and logs once" {
        installTestHooks();
        reset();
        try std.testing.expectEqual(i3c.err_null_ptr, ut_ra8_io_i2c_bus_bind_i3c(null, 0));
        try std.testing.expectEqual(@as(u32, 1), errors_logged);
    }

    test "bind rejects channel 1 and up without touching the bus" {
        installTestHooks();
        reset();
        var b = ut_Bus{ .iface = null, .ctx = null };
        try std.testing.expectEqual(i3c.err_invalid_arg, ut_ra8_io_i2c_bus_bind_i3c(&b, i3c.channel_count));
        try std.testing.expectEqual(i3c.err_invalid_arg, ut_ra8_io_i2c_bus_bind_i3c(&b, 0xFF));
        try std.testing.expect(b.iface == null and b.ctx == null);
        try std.testing.expectEqual(@as(u32, 0), errors_logged);
    }

    test "bind fills the vtable and packs channel 0 into ctx" {
        installTestHooks();
        reset();
        const b0 = try bound(0);
        try std.testing.expect(b0.iface == &i3c.iface);
        try std.testing.expectEqual(@as(u8, 0), i3c.channelOf(b0.ctx));
    }

    test "write inverts send_stop into the driver's restart flag" {
        installTestHooks();
        reset();
        const b = try bound(0);
        const tx = [_]u8{ 0x81, 0x40 };
        try std.testing.expectEqual(i3c.ok, b.iface.?.write.?(b.ctx, 0x5D, &tx, 2, false));
        try std.testing.expectEqual(@as(u8, 0), last_channel);
        try std.testing.expectEqual(@as(u8, 0x5D), last_addr);
        try std.testing.expect(last_wr == @as(?[*]const u8, &tx));
        try std.testing.expectEqual(@as(u32, 2), last_wr_len);
        try std.testing.expect(last_restart);
        _ = b.iface.?.write.?(b.ctx, 0x5D, &tx, 1, true);
        try std.testing.expect(!last_restart);
    }

    test "read forwards address, buffer and length and never asks for a restart" {
        installTestHooks();
        reset();
        const b = try bound(0);
        var rx: [6]u8 = @splat(0);
        last_restart = true;
        try std.testing.expectEqual(i3c.ok, b.iface.?.read.?(b.ctx, 0x36, &rx, 6));
        try std.testing.expect(!last_restart);
        try std.testing.expectEqual(@as(u8, 0), last_channel);
        try std.testing.expectEqual(@as(u8, 0x36), last_addr);
        try std.testing.expect(last_rd == @as(?[*]u8, &rx));
        try std.testing.expectEqual(@as(u32, 6), last_rd_len);
    }

    test "transfer forwards both phases" {
        installTestHooks();
        reset();
        const b = try bound(0);
        const reg = [_]u8{0x0F};
        var rx: [2]u8 = @splat(0);
        try std.testing.expectEqual(i3c.ok, b.iface.?.transfer.?(b.ctx, 0x6A, &reg, 1, &rx, 2));
        try std.testing.expectEqual(@as(u8, 0), last_channel);
        try std.testing.expectEqual(@as(u8, 0x6A), last_addr);
        try std.testing.expect(last_wr == @as(?[*]const u8, &reg));
        try std.testing.expectEqual(@as(u32, 1), last_wr_len);
        try std.testing.expect(last_rd == @as(?[*]u8, &rx));
        try std.testing.expectEqual(@as(u32, 2), last_rd_len);
    }

    test "a driver error passes straight back through every trampoline" {
        installTestHooks();
        reset();
        const b = try bound(0);
        result = err_nack;
        try std.testing.expectEqual(err_nack, b.iface.?.write.?(b.ctx, 0x50, null, 0, true));
        try std.testing.expectEqual(err_nack, b.iface.?.read.?(b.ctx, 0x50, null, 0));
        try std.testing.expectEqual(err_nack, b.iface.?.transfer.?(b.ctx, 0x50, null, 0, null, 0));
        try std.testing.expectEqual(@as(u32, 3), calls);
    }

    fn installTestHooks() void {
        io.hooks.log.emit_error = ut_ra8_log_emit_error;
        io.hooks.i3c.write = ut_ra8_i3c_write;
        io.hooks.i3c.read = ut_ra8_i3c_read;
        io.hooks.i3c.transfer = ut_ra8_i3c_transfer;
        io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
    }
};

pub const bind = ra8_io_i2c_bus_bind_i3c;
