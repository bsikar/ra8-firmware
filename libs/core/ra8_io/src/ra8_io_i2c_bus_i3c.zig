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

fn ra8_log_emit_error(t: [*:0]const u8, m: [*:0]const u8) void {
    io_hooks.log.emit_error(t, m);
}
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
fn write(ctx: ?*anyopaque, addr: u8, data: ?[*]const u8, len: u32, send_stop: bool) callconv(.c) u16 {
    return ra8_i3c_write(channelOf(ctx), addr, data, len, !send_stop);
}

/// A facade read always ends the transaction, so it never asks for a restart.
fn read(ctx: ?*anyopaque, addr: u8, data: ?[*]u8, len: u32) callconv(.c) u16 {
    return ra8_i3c_read(channelOf(ctx), addr, data, len, false);
}

fn transfer(ctx: ?*anyopaque, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) callconv(.c) u16 {
    return ra8_i3c_transfer(channelOf(ctx), addr, wr, wr_len, rd, rd_len);
}

pub const iface = Iface{ .write = &write, .read = &read, .transfer = &transfer };

pub fn ra8_io_i2c_bus_bind_i3c(bus: ?*Bus, channel: u8) u16 {
    const b = bus orelse {
        ra8_log_emit_error(tag, "bus must not be nullptr");
        return err_null_ptr;
    };
    if (channel >= channel_count) return err_invalid_arg;
    b.iface = &iface;
    b.ctx = @ptrFromInt(@as(usize, channel));
    return ok;
}
