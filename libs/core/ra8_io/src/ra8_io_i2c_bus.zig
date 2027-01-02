//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ABI of the ra8_io I2C bus front end (RA8FW-714):
//! validate the bus, then dispatch through the bound backend vtable, and
//! bridge a bound bus onto the Ring-3 ra8_i2c_bus_ops_t seam. Replaces
//! ra8_io_i2c_bus, which is deleted. The vtable shape is the one the RIIC
//! unit pins against src/ra8_io_i2c_bus_internal.

const io_err = @import("err.zig");
const io_log = @import("log.zig");

const riic = @import("ra8_io_types.zig").i2c;

pub const Iface = riic.Iface;
pub const Bus = riic.Bus;

const tag = "ra8_io_i2c_bus";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok: u16 = io_err.ok;
pub const err_not_initialized: u16 = io_err.not_initialized;
pub const err_null_ptr: u16 = io_err.null_ptr;

pub const Ops = @import("ra8_io_types.zig").i2c.BusOps;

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

pub fn ra8_io_i2c_bus_write(bus: ?*const Bus, addr: u8, data: ?[*]const u8, len: u32, send_stop: bool) u16 {
    const b = switch (vtable(bus)) {
        .bound => |b| b,
        .err => |e| return e,
    };
    const op = b.iface.write orelse return missing("backend write op missing");
    return op(b.bus.ctx, addr, data, len, send_stop);
}

pub fn ra8_io_i2c_bus_read(bus: ?*const Bus, addr: u8, data: ?[*]u8, len: u32) u16 {
    const b = switch (vtable(bus)) {
        .bound => |b| b,
        .err => |e| return e,
    };
    const op = b.iface.read orelse return missing("backend read op missing");
    return op(b.bus.ctx, addr, data, len);
}

pub fn ra8_io_i2c_bus_transfer(bus: ?*const Bus, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) u16 {
    const b = switch (vtable(bus)) {
        .bound => |b| b,
        .err => |e| return e,
    };
    const op = b.iface.transfer orelse return missing("backend transfer op missing");
    return op(b.bus.ctx, addr, wr, wr_len, rd, rd_len);
}

/// The trampolines as_ops installs: ctx is the bound bus itself.
fn busOf(ctx: ?*anyopaque) ?*const Bus {
    return @ptrCast(@alignCast(ctx));
}

fn opsWrite(ctx: ?*anyopaque, addr: u8, data: ?[*]const u8, len: u32, send_stop: bool) u16 {
    const bus = busOf(ctx) orelse return missing("ctx (i2c bus) must not be nullptr");
    return ra8_io_i2c_bus_write(bus, addr, data, len, send_stop);
}

fn opsRead(ctx: ?*anyopaque, addr: u8, data: ?[*]u8, len: u32) u16 {
    const bus = busOf(ctx) orelse return missing("ctx (i2c bus) must not be nullptr");
    return ra8_io_i2c_bus_read(bus, addr, data, len);
}

fn opsTransfer(ctx: ?*anyopaque, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) u16 {
    const bus = busOf(ctx) orelse return missing("ctx (i2c bus) must not be nullptr");
    return ra8_io_i2c_bus_transfer(bus, addr, wr, wr_len, rd, rd_len);
}

pub fn ra8_io_i2c_bus_as_ops(bus: ?*const Bus, out: ?*Ops) u16 {
    const b = switch (vtable(bus)) {
        .bound => |b| b,
        .err => |e| return e,
    };
    const o = out orelse return missing("out must not be nullptr");
    o.write = &opsWrite;
    o.read = &opsRead;
    o.transfer = &opsTransfer;
    o.ctx = @ptrCast(@constCast(b.bus));
    return ok;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // The ra8_io I2C bus front end (RA8FW-714): validation, dispatch through a
    // bound backend, and the as_ops bridge, against a fake backend vtable.

    const std = @import("std");
    const io = @import("test_root.zig");
    const front = io.i2c_bus;
    const ut_Bus = front.Bus;
    const ut_Iface = front.Iface;
    const ut_Ops = front.Ops;

    const err_nack: u16 = io_err.exists;

    var errors_logged: u32 = 0;
    var calls: u32 = 0;
    var last_ctx: ?*anyopaque = null;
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

    fn fakeWrite(ctx: ?*anyopaque, addr: u8, data: ?[*]const u8, len: u32, send_stop: bool) u16 {
        calls += 1;
        last_ctx = ctx;
        last_addr = addr;
        last_wr = data;
        last_wr_len = len;
        last_stop = send_stop;
        return result;
    }

    fn fakeRead(ctx: ?*anyopaque, addr: u8, data: ?[*]u8, len: u32) u16 {
        calls += 1;
        last_ctx = ctx;
        last_addr = addr;
        last_rd = data;
        last_rd_len = len;
        return result;
    }

    fn fakeTransfer(ctx: ?*anyopaque, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) u16 {
        calls += 1;
        last_ctx = ctx;
        last_addr = addr;
        last_wr = wr;
        last_wr_len = wr_len;
        last_rd = rd;
        last_rd_len = rd_len;
        return result;
    }

    const fake = ut_Iface{ .write = &fakeWrite, .read = &fakeRead, .transfer = &fakeTransfer };
    const no_ops = ut_Iface{ .write = null, .read = null, .transfer = null };
    var cookie: u32 = 0xC0FFEE;

    // The other units in the same archive need these to link; unused here.
    fn ra8_log_set_byte_sink(_: ?io.log.ByteSink, _: ?*anyopaque) void {}
    const ut_ra8_io_i2c_bus_write = io.i2c_bus.ra8_io_i2c_bus_write;
    const ut_ra8_io_i2c_bus_read = io.i2c_bus.ra8_io_i2c_bus_read;
    const ut_ra8_io_i2c_bus_transfer = io.i2c_bus.ra8_io_i2c_bus_transfer;
    const ut_ra8_io_i2c_bus_as_ops = io.i2c_bus.ra8_io_i2c_bus_as_ops;

    fn reset() void {
        errors_logged = 0;
        calls = 0;
        last_ctx = null;
        result = 0;
    }

    fn boundBus() ut_Bus {
        return .{ .iface = &fake, .ctx = &cookie };
    }

    test "a null bus is a null pointer and an unbound bus is not initialized" {
        installTestHooks();
        reset();
        const unbound = ut_Bus{ .iface = null, .ctx = null };
        var rx = [_]u8{0};
        try std.testing.expectEqual(front.err_null_ptr, ut_ra8_io_i2c_bus_write(null, 0x50, null, 0, true));
        try std.testing.expectEqual(front.err_null_ptr, ut_ra8_io_i2c_bus_read(null, 0x50, &rx, 1));
        try std.testing.expectEqual(front.err_null_ptr, ut_ra8_io_i2c_bus_transfer(null, 0x50, null, 0, &rx, 1));
        try std.testing.expectEqual(front.err_not_initialized, ut_ra8_io_i2c_bus_write(&unbound, 0x50, null, 0, true));
        try std.testing.expectEqual(front.err_not_initialized, ut_ra8_io_i2c_bus_read(&unbound, 0x50, &rx, 1));
        try std.testing.expectEqual(front.err_not_initialized, ut_ra8_io_i2c_bus_transfer(&unbound, 0x50, null, 0, &rx, 1));
        try std.testing.expectEqual(@as(u32, 0), calls);
        try std.testing.expectEqual(@as(u32, 0), errors_logged);
    }

    test "a missing backend op is logged and reported as a null pointer" {
        installTestHooks();
        reset();
        const b = ut_Bus{ .iface = &no_ops, .ctx = &cookie };
        var rx = [_]u8{0};
        try std.testing.expectEqual(front.err_null_ptr, ut_ra8_io_i2c_bus_write(&b, 0x50, null, 0, true));
        try std.testing.expectEqual(front.err_null_ptr, ut_ra8_io_i2c_bus_read(&b, 0x50, &rx, 1));
        try std.testing.expectEqual(front.err_null_ptr, ut_ra8_io_i2c_bus_transfer(&b, 0x50, null, 0, &rx, 1));
        try std.testing.expectEqual(@as(u32, 3), errors_logged);
    }

    test "write, read and transfer dispatch to the backend with its ctx" {
        installTestHooks();
        reset();
        const b = boundBus();
        const tx = [_]u8{ 0x0F, 0x01 };
        var rx: [4]u8 = @splat(0);
        try std.testing.expectEqual(front.ok, ut_ra8_io_i2c_bus_write(&b, 0x5D, &tx, 2, false));
        try std.testing.expect(last_ctx == @as(?*anyopaque, &cookie));
        try std.testing.expectEqual(@as(u8, 0x5D), last_addr);
        try std.testing.expectEqual(@as(u32, 2), last_wr_len);
        try std.testing.expect(!last_stop);
        try std.testing.expectEqual(front.ok, ut_ra8_io_i2c_bus_read(&b, 0x36, &rx, 4));
        try std.testing.expectEqual(@as(u8, 0x36), last_addr);
        try std.testing.expect(last_rd == @as(?[*]u8, &rx));
        try std.testing.expectEqual(@as(u32, 4), last_rd_len);
        try std.testing.expectEqual(front.ok, ut_ra8_io_i2c_bus_transfer(&b, 0x6A, &tx, 1, &rx, 2));
        try std.testing.expectEqual(@as(u8, 0x6A), last_addr);
        try std.testing.expectEqual(@as(u32, 1), last_wr_len);
        try std.testing.expectEqual(@as(u32, 2), last_rd_len);
        try std.testing.expectEqual(@as(u32, 3), calls);
    }

    test "a backend error passes straight back" {
        installTestHooks();
        reset();
        const b = boundBus();
        result = err_nack;
        try std.testing.expectEqual(err_nack, ut_ra8_io_i2c_bus_write(&b, 0x50, null, 0, true));
        try std.testing.expectEqual(err_nack, ut_ra8_io_i2c_bus_read(&b, 0x50, null, 0));
        try std.testing.expectEqual(err_nack, ut_ra8_io_i2c_bus_transfer(&b, 0x50, null, 0, null, 0));
    }

    test "as_ops validates the bus first, then the out pointer" {
        installTestHooks();
        reset();
        var ops: ut_Ops = undefined;
        const unbound = ut_Bus{ .iface = null, .ctx = null };
        try std.testing.expectEqual(front.err_null_ptr, ut_ra8_io_i2c_bus_as_ops(null, &ops));
        try std.testing.expectEqual(front.err_not_initialized, ut_ra8_io_i2c_bus_as_ops(&unbound, &ops));
        try std.testing.expectEqual(@as(u32, 0), errors_logged);
        const b = boundBus();
        try std.testing.expectEqual(front.err_null_ptr, ut_ra8_io_i2c_bus_as_ops(&b, null));
        try std.testing.expectEqual(@as(u32, 1), errors_logged);
    }

    test "as_ops trampolines forward through the bus to the backend" {
        installTestHooks();
        reset();
        const b = boundBus();
        var ops: ut_Ops = undefined;
        try std.testing.expectEqual(front.ok, ut_ra8_io_i2c_bus_as_ops(&b, &ops));
        try std.testing.expect(ops.ctx == @as(?*anyopaque, @ptrCast(@constCast(&b))));
        const tx = [_]u8{0xAA};
        var rx: [2]u8 = @splat(0);
        try std.testing.expectEqual(front.ok, ops.write.?(ops.ctx, 0x48, &tx, 1, true));
        try std.testing.expect(last_stop);
        try std.testing.expect(last_ctx == @as(?*anyopaque, &cookie));
        try std.testing.expectEqual(front.ok, ops.read.?(ops.ctx, 0x48, &rx, 2));
        try std.testing.expectEqual(@as(u32, 2), last_rd_len);
        try std.testing.expectEqual(front.ok, ops.transfer.?(ops.ctx, 0x48, &tx, 1, &rx, 2));
        try std.testing.expectEqual(@as(u32, 3), calls);
    }

    test "as_ops trampolines reject a null ctx and log it" {
        installTestHooks();
        reset();
        const b = boundBus();
        var ops: ut_Ops = undefined;
        try std.testing.expectEqual(front.ok, ut_ra8_io_i2c_bus_as_ops(&b, &ops));
        try std.testing.expectEqual(front.err_null_ptr, ops.write.?(null, 0x48, null, 0, true));
        try std.testing.expectEqual(front.err_null_ptr, ops.read.?(null, 0x48, null, 0));
        try std.testing.expectEqual(front.err_null_ptr, ops.transfer.?(null, 0x48, null, 0, null, 0));
        try std.testing.expectEqual(@as(u32, 3), errors_logged);
        try std.testing.expectEqual(@as(u32, 0), calls);
    }

    fn installTestHooks() void {
        io.hooks.log.emit_error = ut_ra8_log_emit_error;
        io.hooks.log.set_byte_sink = ra8_log_set_byte_sink;
    }
};

pub const write = ra8_io_i2c_bus_write;
pub const read = ra8_io_i2c_bus_read;
pub const transfer = ra8_io_i2c_bus_transfer;
pub const asOps = ra8_io_i2c_bus_as_ops;
