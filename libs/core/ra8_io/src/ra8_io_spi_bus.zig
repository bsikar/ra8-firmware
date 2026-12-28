//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ABI of the ra8_io SPI bus front end (RA8FW-707):
//! validate the bus, then dispatch through the bound backend vtable. Replaces
//! ra8_io_spi_bus, which is deleted. The vtable shape is the one the spi_b
//! unit pins against src/ra8_io_spi_bus_internal.

const io_hooks = @import("io_hooks.zig");
const spib = @import("ra8_io_types.zig").spi;

pub const Iface = spib.Iface;
pub const Bus = spib.Bus;

const tag = "ra8_io_spi_bus";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok: u16 = 0;
pub const err_not_initialized: u16 = 0x10F;
pub const err_null_ptr: u16 = 0x504;

pub const Ops = @import("ra8_io_types.zig").spi.BusOps;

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
fn opsXfer8(ctx: ?*anyopaque, tx: u8, rx: ?*u8) callconv(.c) u16 {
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
