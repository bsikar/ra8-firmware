//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `ulpt` peripheral register definitions and MMIO accessors.

pub const ra8_ulpt_addr_t = usize;
pub const k_ra8_ulpt0_base_addr: ra8_ulpt_addr_t = 0x40220000;
pub const k_ra8_ulpt1_base_addr: ra8_ulpt_addr_t = 0x40220100;

pub const ra8_ulpt_limits_t = u16;
pub const k_ra8_ulpt_channel_count: ra8_ulpt_limits_t = 2;
pub const k_ra8_ulpt_channel_stride: ra8_ulpt_limits_t = 0x100;

pub const ra8_ulptcr_bit_t = u8;
pub const k_ra8_ulpt_bit_tstart: ra8_ulptcr_bit_t = 0;
pub const k_ra8_ulpt_bit_tcstf: ra8_ulptcr_bit_t = 1;
pub const k_ra8_ulpt_bit_tstop: ra8_ulptcr_bit_t = 2;
pub const k_ra8_ulpt_bit_tunf: ra8_ulptcr_bit_t = 4;
pub const k_ra8_ulpt_bit_tedga: ra8_ulptcr_bit_t = 5;
pub const k_ra8_ulpt_bit_tedgb: ra8_ulptcr_bit_t = 6;

pub const ra8_ulpt_mask_t = u8;
pub const k_ra8_ulpt_mask_tstart: ra8_ulpt_mask_t = 0x01;
pub const k_ra8_ulpt_mask_tcstf: ra8_ulpt_mask_t = 0x02;
pub const k_ra8_ulpt_mask_tstop: ra8_ulpt_mask_t = 0x04;

pub const r_ulpt_regs_t = extern struct {
    ULPTCNT: u32,
    ULPTCMA: u32,
    ULPTCMB: u32,
    ULPTCR: u8,
    ULPTMR1: u8,
    ULPTMR2: u8,
    ULPTMR3: u8,
    ULPTIOC: u8,
};

pub inline fn ra8_ulpt(channel: u8) ?*volatile r_ulpt_regs_t {
    if (@as(u32, @intCast(@as(u16, channel))) >= @as(u32, @intCast(k_ra8_ulpt_channel_count))) return null;
    return @ptrFromInt((@as(usize, k_ra8_ulpt0_base_addr + (channel) * @as(usize, @intCast(k_ra8_ulpt_channel_stride)))));
}
