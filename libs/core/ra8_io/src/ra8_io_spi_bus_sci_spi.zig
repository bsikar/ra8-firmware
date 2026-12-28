//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Exported ABI of `ra8_io_spi_bus_sci_spi` (RA8FW-703): binds an SCI channel
//! in simple-SPI mode (SCI0..SCI9) behind the ra8_io SPI bus vtable. Each
//! trampoline forwards to the unmodified ra8_sci_spi_* driver with the
//! channel carried in ctx. SCI SPI frames are 8-bit only. Replaces
//! ra8_io_spi_bus_sci_spi, which is deleted. Iface and Bus come from the
//! SPI_B unit so there is one Zig mirror of the C vtable.

const io_hooks = @import("io_hooks.zig");
const spib = @import("ra8_io_types.zig").spi;
pub const Iface = spib.Iface;
pub const Bus = spib.Bus;
const channelOf = spib.channelOf;

const tag = "ra8_io_spi_bus_sci_spi";

/// ra8_err_t values this unit returns (ra8_err).
pub const ok: u16 = 0;
pub const err_invalid_arg: u16 = 0x103;
pub const err_not_supported: u16 = 0x107;
pub const err_null_ptr: u16 = 0x504;

/// ra8_sci_regs: ra8_sci_channel_count (SCI0..SCI9).
pub const channel_count: u8 = 10;
/// ra8_spi: ra8_spi_width_8, the only frame width SCI SPI carries.
pub const width_8: u8 = 7;

fn ra8_log_emit_error(t: [*:0]const u8, m: [*:0]const u8) void {
    io_hooks.log.emit_error(t, m);
}
fn ra8_sci_spi_xfer8(ch: u8, tx: u8, rx: ?*u8) u16 {
    return io_hooks.sci_spi.xfer8(ch, tx, rx);
}
fn ra8_sci_spi_xfer(ch: u8, tx: ?[*]const u8, rx: ?[*]u8, len: u32) u16 {
    return io_hooks.sci_spi.xfer(ch, tx, rx, len);
}
fn ra8_sci_spi_set_clock(ch: u8, baud_hz: u32, pclk_hz: u32) u16 {
    return io_hooks.sci_spi.set_clock(ch, baud_hz, pclk_hz);
}

fn xfer8(ctx: ?*anyopaque, tx: u8, rx: ?*u8) callconv(.c) u16 {
    return ra8_sci_spi_xfer8(channelOf(ctx), tx, rx);
}

fn writeRead(ctx: ?*anyopaque, tx: ?*const anyopaque, rx: ?*anyopaque, len: u32, width: u8) callconv(.c) u16 {
    if (width != width_8) return err_not_supported;
    return ra8_sci_spi_xfer(channelOf(ctx), @ptrCast(tx), @ptrCast(rx), len);
}

fn setClock(ctx: ?*anyopaque, baud_hz: u32, pclk_hz: u32) callconv(.c) u16 {
    return ra8_sci_spi_set_clock(channelOf(ctx), baud_hz, pclk_hz);
}

pub const iface = Iface{ .xfer8 = &xfer8, .write_read = &writeRead, .set_clock = &setClock };

pub fn ra8_io_spi_bus_bind_sci_spi(bus: ?*Bus, channel: u8) u16 {
    const b = bus orelse {
        ra8_log_emit_error(tag, "bus must not be nullptr");
        return err_null_ptr;
    };
    if (channel >= channel_count) return err_invalid_arg;
    b.iface = &iface;
    b.ctx = @ptrFromInt(@as(usize, channel));
    return ok;
}
