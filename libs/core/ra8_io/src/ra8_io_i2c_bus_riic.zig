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
const tag = "ra8_io_i2c_bus_riic";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_null_ptr: u16 = 0x504;

/// ra8_i2c_regs: ra8_i2c_channel_count (HUM Ch 39.1, three channels).
pub const channel_count: u8 = 3;

const types = @import("ra8_io_types.zig").i2c;
pub const Iface = types.Iface;
pub const Bus = types.Bus;

fn ra8_log_emit_error(t: [*:0]const u8, m: [*:0]const u8) void {
    io_hooks.log.emit_error(t, m);
}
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

fn write(ctx: ?*anyopaque, addr: u8, data: ?[*]const u8, len: u32, send_stop: bool) callconv(.c) u16 {
    return ra8_i2c_write(channelOf(ctx), addr, data, len, send_stop);
}

fn read(ctx: ?*anyopaque, addr: u8, data: ?[*]u8, len: u32) callconv(.c) u16 {
    return ra8_i2c_read(channelOf(ctx), addr, data, len);
}

fn transfer(ctx: ?*anyopaque, addr: u8, wr: ?[*]const u8, wr_len: u32, rd: ?[*]u8, rd_len: u32) callconv(.c) u16 {
    return ra8_i2c_transfer(channelOf(ctx), addr, wr, wr_len, rd, rd_len);
}

pub const iface = Iface{ .write = &write, .read = &read, .transfer = &transfer };

pub fn ra8_io_i2c_bus_bind_riic(bus: ?*Bus, channel: u8) u16 {
    const b = bus orelse {
        ra8_log_emit_error(tag, "bus must not be nullptr");
        return err_null_ptr;
    };
    if (channel >= channel_count) return err_invalid_arg;
    b.iface = &iface;
    b.ctx = @ptrFromInt(@as(usize, channel));
    return ok;
}
