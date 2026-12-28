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
const tag = "ra8_io_spi_bus_spi_b";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_null_ptr: u16 = 0x504;

/// ra8_spi_regs: ra8_spi_b_channel_count (SPI0 + SPI1).
pub const channel_count: u8 = 2;

const types = @import("ra8_io_types.zig").spi;
pub const Iface = types.Iface;
pub const Bus = types.Bus;

fn ra8_log_emit_error(t: [*:0]const u8, m: [*:0]const u8) void {
    io_hooks.log.emit_error(t, m);
}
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

fn xfer8(ctx: ?*anyopaque, tx: u8, rx: ?*u8) callconv(.c) u16 {
    return ra8_spi_xfer8(channelOf(ctx), tx, rx);
}

fn writeRead(ctx: ?*anyopaque, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, width: u8) callconv(.c) u16 {
    return ra8_spi_write_read(channelOf(ctx), tx, rx, len, width);
}

fn setClock(ctx: ?*anyopaque, baud_hz: u32, pclk_hz: u32) callconv(.c) u16 {
    return ra8_spi_set_clock(channelOf(ctx), baud_hz, pclk_hz);
}

pub const iface = Iface{ .xfer8 = &xfer8, .write_read = &writeRead, .set_clock = &setClock };

pub fn ra8_io_spi_bus_bind_spi_b(bus: ?*Bus, channel: u8) u16 {
    const b = bus orelse {
        ra8_log_emit_error(tag, "bus must not be nullptr");
        return err_null_ptr;
    };
    if (channel >= channel_count) return err_invalid_arg;
    b.iface = &iface;
    b.ctx = @ptrFromInt(@as(usize, channel));
    return ok;
}
