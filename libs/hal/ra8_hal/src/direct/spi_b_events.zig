//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for the SPI_B transfer handler, Stop-mode and ISR dispatch calls,
//! plus the per-channel state table (RA8FW-894, was part of ra8_spi_b).
//! HUM Ch 43.2.3 "SPCR" p 2884, Ch 11.2.7 "MSTPCRB" p 444.

const common = @import("../hal_common.zig");
const clock = @import("../internal/spi_b_clock.zig");
const events = @import("../internal/spi_b_events.zig");

const channel_count: u8 = 2;
const bases = [channel_count]usize{ 0x4035_C000, 0x4035_C100 };
const mstp_ids = [channel_count]u16{ (1 << 8) | 19, (1 << 8) | 18 }; // MSTPB19 SPI0, MSTPB18 SPI1
const spcr_off = 0x08;
const spsr_off = 0x50;
const spsrc_off = 0x68;

/// Also written by ra8_spi_init / ra8_spi_deinit (direct/spi_b_setup.zig).
pub var ra8_spi_state: [channel_count]events.State = @splat(.{});

inline fn ra8_spi_state_ptr() *[channel_count]events.State {
    return &ra8_spi_state;
}

fn reg(channel: u8, off: usize) *volatile u32 {
    return @ptrFromInt(bases[channel] + off);
}

pub fn ra8_spi_attach_transfer_handler(channel: u8, cb: ?events.CompleteFn, ctx: ?*anyopaque) u16 {
    if (channel >= channel_count) return common.err_invalid_arg;
    const irq = common.irqSave();
    defer common.irqRestore(irq);
    ra8_spi_state_ptr().*[channel].ctx = ctx;
    ra8_spi_state_ptr().*[channel].cb = cb;
    return common.ok;
}

/// Clear SPE, then gate the module clock.
pub fn ra8_spi_enter_stop(channel: u8) u16 {
    if (channel >= channel_count) return common.err_invalid_arg;
    reg(channel, spcr_off).* = 0;
    return common.ra8_mstp_disable(mstp_ids[channel]);
}

pub fn ra8_spi_exit_stop(channel: u8) u16 {
    if (channel >= channel_count) return common.err_invalid_arg;
    return common.ra8_mstp_enable(mstp_ids[channel]);
}

/// Placeholder until NVIC wiring routes SPTI; the C was a no-op too.
pub fn ra8_spi_dispatch_spti(channel: u8) void {
    _ = channel;
}

/// Placeholder until NVIC wiring routes SPRI; the C was a no-op too.
pub fn ra8_spi_dispatch_spri(channel: u8) void {
    _ = channel;
}

/// Snapshot the error flags, clear them through SPSRC, then report.
pub fn ra8_spi_dispatch_spei(channel: u8) void {
    if (channel >= channel_count) return;
    const mask = clock.errMask(reg(channel, spsr_off).*);
    reg(channel, spsrc_off).* = clock.spsr_errs;
    events.report(ra8_spi_state_ptr().*[channel], mask);
}
