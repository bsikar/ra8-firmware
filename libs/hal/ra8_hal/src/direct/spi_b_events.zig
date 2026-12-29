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
/// SPSR/SPSRC bit positions (HUM Ch 43.2.9 p 2898, Ch 43.2.13 p 2905, R01UH1065EJ).
const spsr_sptef: u32 = 0x2000_0000;
const spsr_sprf: u32 = 0x8000_0000;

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

/// Clear SPTEF through SPSRC and notify the attached transfer handler with
/// zero error mask when TX buffer empty is pending (HUM Ch 43.2.9/43.2.13).
pub fn ra8_spi_dispatch_spti(channel: u8) void {
    if (channel >= channel_count) return;
    if ((reg(channel, spsr_off).* & spsr_sptef) == 0) return;
    reg(channel, spsrc_off).* = spsr_sptef;
    const state = ra8_spi_state_ptr().*[channel];
    if (state.cb) |cb| cb(state.ctx, 0);
}

/// Clear SPRF through SPSRC and notify the attached transfer handler with
/// zero error mask when RX buffer full is pending (HUM Ch 43.2.9/43.2.13).
pub fn ra8_spi_dispatch_spri(channel: u8) void {
    if (channel >= channel_count) return;
    if ((reg(channel, spsr_off).* & spsr_sprf) == 0) return;
    reg(channel, spsrc_off).* = spsr_sprf;
    const state = ra8_spi_state_ptr().*[channel];
    if (state.cb) |cb| cb(state.ctx, 0);
}

/// Snapshot the error flags, clear them through SPSRC, then report.
pub fn ra8_spi_dispatch_spei(channel: u8) void {
    if (channel >= channel_count) return;
    const mask = clock.errMask(reg(channel, spsr_off).*);
    reg(channel, spsrc_off).* = clock.spsr_errs;
    events.report(ra8_spi_state_ptr().*[channel], mask);
}
