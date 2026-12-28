//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `gpt` peripheral register definitions and MMIO accessors.

pub const Ra8GptAddr = usize;
pub const k_ra8_gpt0_base_addr: Ra8GptAddr = 0x40322000;
pub const k_ra8_gpt_gtclk_addr: Ra8GptAddr = 0x40323F10;
pub const k_ra8_gpt_odc_base_addr: Ra8GptAddr = 0x40324000;
pub const k_ra8_gpt_ops_base_addr: Ra8GptAddr = 0x40323F00;

pub const Ra8GptLimits = u16;
pub const k_ra8_gpt_channel_count: Ra8GptLimits = 14;
pub const k_ra8_gpt_channel_stride: Ra8GptLimits = 0x100;

pub const RGptChannelRegs = extern struct {
    GTWP: u32,
    GTSTR: u32,
    GTSTP: u32,
    GTCLR: u32,
    GTSSR: u32,
    GTPSR: u32,
    GTCSR: u32,
    GTUPSR: u32,
    GTDNSR: u32,
    GTICASR: u32,
    GTICBSR: u32,
    GTCR: u32,
    GTUDDTYC: u32,
    GTIOR: u32,
    GTINTAD: u32,
    GTST: u32,
    GTBER: u32,
    GTITC: u32,
    GTCNT: u32,
    GTCCR: [6]u32,
    GTPR: u32,
    GTPBR: u32,
    GTPDBR: u32,
    GTADTRA: u32,
    GTADTBRA: u32,
    GTADTDBRA: u32,
    GTADTRB: u32,
    GTADTBRB: u32,
    GTADTDBRB: u32,
    GTDTCR: u32,
    GTDVU: u32,
    GTDVD: u32,
    GTDBU: u32,
    GTDBD: u32,
    GTSOS: u32,
    GTSOTR: u32,
    GTADSMR: u32,
    GTEITC: u32,
    GTEITLI1: u32,
    GTEITLI2: u32,
    GTEITLB: u32,
    GTICLF: u32,
    GTPC: u32,
    GTADCMSC: u32,
    GTADCMSS: u32,
    _reserved0: [2]u32,
    GTSECSR: u32,
    GTSECR: u32,
    _reserved1: [2]u32,
    GTBER2: u32,
    GTOLBR: u32,
    _reserved2: u32,
    GTICCR: u32,
};

pub inline fn ra8_gpt(channel: u8) ?*volatile RGptChannelRegs {
    if (@as(u32, @intCast(@as(u16, channel))) >= @as(u32, @intCast(k_ra8_gpt_channel_count))) return null;
    return @ptrFromInt((@as(usize, k_ra8_gpt0_base_addr + (channel) * @as(usize, @intCast(k_ra8_gpt_channel_stride)))));
}

// Phase B compat aliases for external callers outside libs/hal.
pub const r_gpt_channel_regs_t = RGptChannelRegs;
