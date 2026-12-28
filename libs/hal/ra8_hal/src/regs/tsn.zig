//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `tsn` peripheral register definitions and MMIO accessors.

pub const Ra8TsnAddr = usize;
pub const k_ra8_tsn_ctrl_base_addr: Ra8TsnAddr = 0x40235000;
pub const k_ra8_tsn_cal_base_addr: Ra8TsnAddr = 0x02C1EDA0;

pub const Ra8TscrBit = u8;
pub const k_ra8_tscr_bit_tsoe: Ra8TscrBit = 4;
pub const k_ra8_tscr_bit_tsen: Ra8TscrBit = 7;

pub const Ra8TscrMask = u8;
pub const k_ra8_tscr_mask_tsoe: Ra8TscrMask = (@as(u8, 1) << 4);
pub const k_ra8_tscr_mask_tsen: Ra8TscrMask = (@as(u8, 1) << 7);
pub const k_ra8_tscr_mask_all: Ra8TscrMask = ((@as(u8, 1) << 4) | (@as(u8, 1) << 7));

pub const Ra8TscdrField = u16;
pub const k_ra8_tscdr_data_mask: Ra8TscdrField = 0x0FFF;

pub const RTsnCtrlRegs = extern struct {
    TSCR: u8,
};

pub const RTsnCalRegs = extern struct {
    TSCDR: u32,
    TSCDR2: u32,
};

pub inline fn ra8_tsn() *volatile RTsnCtrlRegs {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_tsn_ctrl_base_addr)));
}

pub inline fn ra8_tsn_cal() *const volatile RTsnCalRegs {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_tsn_cal_base_addr)));
}

pub inline fn ra8_tsn_tscdr() *const volatile u32 {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_tsn_cal_base_addr)));
}

pub const Ra8TsnCal = i32;
pub const k_ra8_tsn_slope_uv_per_c: Ra8TsnCal = 4000;
pub const k_ra8_tsn_ref_temp_degc: Ra8TsnCal = 25;

pub const Ra8TsnAdcConst = i32;
pub const k_ra8_tsn_adc_avcc_uv: Ra8TsnAdcConst = 3300000;
pub const k_ra8_tsn_adc_full_scale: Ra8TsnAdcConst = 4096;
pub const k_ra8_tsn_uv_per_mv: Ra8TsnAdcConst = 1000;

// Phase B compat aliases for external callers outside libs/hal.
pub const r_tsn_cal_regs_t = RTsnCalRegs;
pub const r_tsn_ctrl_regs_t = RTsnCtrlRegs;
