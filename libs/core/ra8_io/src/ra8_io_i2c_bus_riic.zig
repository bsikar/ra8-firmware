//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_i2c_bus_riic` (RA8FW-709): binds the RIIC peripheral
//! (IIC0..IIC2) behind the ra8_io I2C bus vtable. Each trampoline forwards to
//! the unmodified ra8_i2c_* polling driver with the channel carried in ctx;
//! argument checks stay with that driver. Replaces ra8_io_i2c_bus_riic,
//! which is deleted. Iface mirrors struct ra8_io_i2c_bus_iface
//! (src/ra8_io_i2c_bus_internal), which the Zig front end
//! (ra8_io_i2c_bus.zig) dispatches through.

const io_hooks = @import("io_hooks.zig");
const io_err = @import("err.zig");
const io_log = @import("log.zig");
const tag = "ra8_io_i2c_bus_riic";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok: u16 = io_err.ok;
pub const err_invalid_arg: u16 = io_err.invalid_arg;
pub const err_null_ptr: u16 = io_err.null_ptr;

/// ra8_i2c_regs: ra8_i2c_channel_count (HUM Ch 39.1, three channels).
pub const channel_count: u8 = 3;

const types = @import("ra8_io_types.zig").i2c;
pub const Iface = types.Iface;
pub const Bus = types.Bus;

fn ra8_i2c_write(ch: u8, addr: u8, data: ?[*]const u8, len: u32, send_stop: bool) u16 {
    return io_hooks.i2c.write(ch, addr, data, len, send_stop);
}
fn ra8_i2c_read(ch: u8, addr: u8, data: ?[*]u8, len: u32) u16 {
    return io_hooks.i2c.read(ch, addr, data, len);
}
fn ra8_i2c_transfer(ch: u8, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) u16 {
    return io_hooks.i2c.transfer(ch, addr, wr, wr_len, rd, rd_len);
}

/// The channel rides in ctx as an integer, as the C backend did.
pub fn channelOf(ctx: ?*anyopaque) u8 {
    return @truncate(@intFromPtr(ctx));
}

fn write(ctx: ?*anyopaque, addr: u8, data: ?[*]const u8, len: u32, send_stop: bool) u16 {
    return ra8_i2c_write(channelOf(ctx), addr, data, len, send_stop);
}

fn read(ctx: ?*anyopaque, addr: u8, data: ?[*]u8, len: u32) u16 {
    return ra8_i2c_read(channelOf(ctx), addr, data, len);
}

fn transfer(ctx: ?*anyopaque, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) u16 {
    return ra8_i2c_transfer(channelOf(ctx), addr, wr, wr_len, rd, rd_len);
}

pub const iface = Iface{ .write = &write, .read = &read, .transfer = &transfer };

pub fn ra8_io_i2c_bus_bind_riic(bus: ?*Bus, channel: u8) u16 {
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
    // ra8_io_i2c_bus_bind_riic and its trampolines against fake ra8_i2c_*
    // and ra8_log entry points (RA8FW-709).

    const std = @import("std");
    const io = @import("test_root.zig");
    const riic = io.i2c_bus_riic;
    const ut_Bus = riic.Bus;

    const err_nack: u16 = io_err.exists;

    var errors_logged: u32 = 0;
    var calls: u32 = 0;
    var last_channel: u8 = 0xFF;
    var last_addr: u8 = 0;
    var last_wr: ?[*]const u8 = null;
    var last_wr_len: u32 = 0;
    var last_rd: ?[*]u8 = null;
    var last_rd_len: u32 = 0;
    var last_stop: bool = false;
    var result: u16 = 0;

    fn ut_ra8_log_emit_error(_: []const u8, _: []const u8) void {
        errors_logged += 1;
    }

    fn ut_ra8_i2c_write(channel: u8, addr: u8, data: ?[*]const u8, len: u32, send_stop: bool) u16 {
        calls += 1;
        last_channel = channel;
        last_addr = addr;
        last_wr = data;
        last_wr_len = len;
        last_stop = send_stop;
        return result;
    }

    fn ut_ra8_i2c_read(channel: u8, addr: u8, data: ?[*]u8, len: u32) u16 {
        calls += 1;
        last_channel = channel;
        last_addr = addr;
        last_rd = data;
        last_rd_len = len;
        return result;
    }

    fn ut_ra8_i2c_transfer(channel: u8, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) u16 {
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
    const ut_ra8_io_i2c_bus_bind_riic = io.i2c_bus_riic.ra8_io_i2c_bus_bind_riic;

    fn reset() void {
        errors_logged = 0;
        calls = 0;
        last_channel = 0xFF;
        result = 0;
    }

    fn bound(channel: u8) !ut_Bus {
        var b = ut_Bus{ .iface = null, .ctx = null };
        try std.testing.expectEqual(riic.ok, ut_ra8_io_i2c_bus_bind_riic(&b, channel));
        return b;
    }

    test "bind rejects a null bus and logs once" {
        installTestHooks();
        reset();
        try std.testing.expectEqual(riic.err_null_ptr, ut_ra8_io_i2c_bus_bind_riic(null, 0));
        try std.testing.expectEqual(@as(u32, 1), errors_logged);
    }

    test "bind rejects channel 3 and up without touching the bus" {
        installTestHooks();
        reset();
        var b = ut_Bus{ .iface = null, .ctx = null };
        try std.testing.expectEqual(riic.err_invalid_arg, ut_ra8_io_i2c_bus_bind_riic(&b, riic.channel_count));
        try std.testing.expectEqual(riic.err_invalid_arg, ut_ra8_io_i2c_bus_bind_riic(&b, 0xFF));
        try std.testing.expect(b.iface == null and b.ctx == null);
        try std.testing.expectEqual(@as(u32, 0), errors_logged);
    }

    test "bind fills the vtable and packs the channel into ctx" {
        installTestHooks();
        reset();
        const b0 = try bound(0);
        const b2 = try bound(2);
        try std.testing.expect(b0.iface == &riic.iface);
        try std.testing.expectEqual(@as(u8, 0), riic.channelOf(b0.ctx));
        try std.testing.expectEqual(@as(u8, 2), riic.channelOf(b2.ctx));
    }

    test "write forwards channel, address, payload and the stop flag" {
        installTestHooks();
        reset();
        const b = try bound(1);
        const tx = [_]u8{ 0x10, 0x20, 0x30 };
        try std.testing.expectEqual(riic.ok, b.iface.?.write.?(b.ctx, 0x5D, &tx, 3, false));
        try std.testing.expectEqual(@as(u8, 1), last_channel);
        try std.testing.expectEqual(@as(u8, 0x5D), last_addr);
        try std.testing.expect(last_wr == @as(?[*]const u8, &tx));
        try std.testing.expectEqual(@as(u32, 3), last_wr_len);
        try std.testing.expect(!last_stop);
        _ = b.iface.?.write.?(b.ctx, 0x5D, &tx, 1, true);
        try std.testing.expect(last_stop);
    }

    test "read forwards channel, address, buffer and length" {
        installTestHooks();
        reset();
        const b = try bound(2);
        var rx: [6]u8 = @splat(0);
        try std.testing.expectEqual(riic.ok, b.iface.?.read.?(b.ctx, 0x36, &rx, 6));
        try std.testing.expectEqual(@as(u8, 2), last_channel);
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
        try std.testing.expectEqual(riic.ok, b.iface.?.transfer.?(b.ctx, 0x6A, &reg, 1, &rx, 2));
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
        const b = try bound(1);
        result = err_nack;
        try std.testing.expectEqual(err_nack, b.iface.?.write.?(b.ctx, 0x50, null, 0, true));
        try std.testing.expectEqual(err_nack, b.iface.?.read.?(b.ctx, 0x50, null, 0));
        try std.testing.expectEqual(err_nack, b.iface.?.transfer.?(b.ctx, 0x50, null, 0, null, 0));
        try std.testing.expectEqual(@as(u32, 3), calls);
    }

    fn installTestHooks() void {
        io.hooks.log.emit_error = ut_ra8_log_emit_error;
        io.hooks.i2c.write = ut_ra8_i2c_write;
        io.hooks.i2c.read = ut_ra8_i2c_read;
        io.hooks.i2c.transfer = ut_ra8_i2c_transfer;
        io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
    }
};

pub const bind = ra8_io_i2c_bus_bind_riic;
