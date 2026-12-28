//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ABI of the ra8_io I2C bus front end (RA8FW-714):
//! validate the bus, then dispatch through the bound backend vtable, and
//! bridge a bound bus onto the Ring-3 ra8_i2c_bus_ops_t seam. Replaces
//! ra8_io_i2c_bus, which is deleted. The vtable shape is the one the RIIC
//! unit pins against src/ra8_io_i2c_bus_internal.

const io_hooks = @import("io_hooks.zig");
const riic = @import("ra8_io_types.zig").i2c;

pub const Iface = riic.Iface;
pub const Bus = riic.Bus;

const tag = "ra8_io_i2c_bus";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok: u16 = 0;
pub const err_not_initialized: u16 = 0x10F;
pub const err_null_ptr: u16 = 0x504;

pub const Ops = @import("ra8_io_types.zig").i2c.BusOps;

fn ra8_log_emit_error(t: [*:0]const u8, m: [*:0]const u8) void {
    io_hooks.log.emit_error(t, m);
}

/// The bound vtable, or the error the C front end returned for this bus.
fn vtable(bus: ?*const Bus) union(enum) { bound: struct { bus: *const Bus, iface: *const Iface }, err: u16 } {
    const b = bus orelse return .{ .err = err_null_ptr };
    const i = b.iface orelse return .{ .err = err_not_initialized };
    return .{ .bound = .{ .bus = b, .iface = i } };
}

/// RA8_CHECK_NULL_PTR: log the missing piece once, report a null pointer.
fn missing(message: [*:0]const u8) u16 {
    ra8_log_emit_error(tag, message);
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

fn opsWrite(ctx: ?*anyopaque, addr: u8, data: ?[*]const u8, len: u32, send_stop: bool) callconv(.c) u16 {
    const bus = busOf(ctx) orelse return missing("ctx (i2c bus) must not be nullptr");
    return ra8_io_i2c_bus_write(bus, addr, data, len, send_stop);
}

fn opsRead(ctx: ?*anyopaque, addr: u8, data: ?[*]u8, len: u32) callconv(.c) u16 {
    const bus = busOf(ctx) orelse return missing("ctx (i2c bus) must not be nullptr");
    return ra8_io_i2c_bus_read(bus, addr, data, len);
}

fn opsTransfer(ctx: ?*anyopaque, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) callconv(.c) u16 {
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
