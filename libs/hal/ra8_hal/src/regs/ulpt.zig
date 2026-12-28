//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `ulpt` peripheral register definitions and MMIO accessors.

pub const Ra8UlptAddr = usize;
pub const k_ra8_ulpt0_base_addr: Ra8UlptAddr = 0x40220000;
pub const k_ra8_ulpt1_base_addr: Ra8UlptAddr = 0x40220100;

pub const Ra8UlptLimits = u16;
pub const k_ra8_ulpt_channel_count: Ra8UlptLimits = 2;
pub const k_ra8_ulpt_channel_stride: Ra8UlptLimits = 0x100;

pub const Ra8UlptcrBit = u8;
pub const k_ra8_ulpt_bit_tstart: Ra8UlptcrBit = 0;
pub const k_ra8_ulpt_bit_tcstf: Ra8UlptcrBit = 1;
pub const k_ra8_ulpt_bit_tstop: Ra8UlptcrBit = 2;
pub const k_ra8_ulpt_bit_tunf: Ra8UlptcrBit = 4;
pub const k_ra8_ulpt_bit_tedga: Ra8UlptcrBit = 5;
pub const k_ra8_ulpt_bit_tedgb: Ra8UlptcrBit = 6;

pub const Ra8UlptMask = u8;
pub const k_ra8_ulpt_mask_tstart: Ra8UlptMask = 0x01;
pub const k_ra8_ulpt_mask_tcstf: Ra8UlptMask = 0x02;
pub const k_ra8_ulpt_mask_tstop: Ra8UlptMask = 0x04;

pub const RUlptRegs = extern struct {
    ULPTCNT: u32,
    ULPTCMA: u32,
    ULPTCMB: u32,
    ULPTCR: u8,
    ULPTMR1: u8,
    ULPTMR2: u8,
    ULPTMR3: u8,
    ULPTIOC: u8,
};

pub inline fn ra8_ulpt(channel: u8) ?*volatile RUlptRegs {
    if (@as(u32, @intCast(@as(u16, channel))) >= @as(u32, @intCast(k_ra8_ulpt_channel_count))) return null;
    return @ptrFromInt((@as(usize, k_ra8_ulpt0_base_addr + (channel) * @as(usize, @intCast(k_ra8_ulpt_channel_stride)))));
}

// Phase B compat aliases for external callers outside libs/hal.
pub const r_ulpt_regs_t = RUlptRegs;
