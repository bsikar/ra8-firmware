//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `tsn` peripheral register definitions and MMIO accessors.

pub const ra8_tsn_addr_t = usize;
pub const k_ra8_tsn_ctrl_base_addr: ra8_tsn_addr_t = 0x40235000;
pub const k_ra8_tsn_cal_base_addr: ra8_tsn_addr_t = 0x02C1EDA0;

pub const ra8_tscr_bit_t = u8;
pub const k_ra8_tscr_bit_tsoe: ra8_tscr_bit_t = 4;
pub const k_ra8_tscr_bit_tsen: ra8_tscr_bit_t = 7;

pub const ra8_tscr_mask_t = u8;
pub const k_ra8_tscr_mask_tsoe: ra8_tscr_mask_t = (@as(u8, 1) << 4);
pub const k_ra8_tscr_mask_tsen: ra8_tscr_mask_t = (@as(u8, 1) << 7);
pub const k_ra8_tscr_mask_all: ra8_tscr_mask_t = ((@as(u8, 1) << 4) | (@as(u8, 1) << 7));

pub const ra8_tscdr_field_t = u16;
pub const k_ra8_tscdr_data_mask: ra8_tscdr_field_t = 0x0FFF;

pub const r_tsn_ctrl_regs_t = extern struct {
    TSCR: u8,
};

pub const r_tsn_cal_regs_t = extern struct {
    TSCDR: u32,
    TSCDR2: u32,
};

pub inline fn ra8_tsn() *volatile r_tsn_ctrl_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_tsn_ctrl_base_addr)));
}

pub inline fn ra8_tsn_cal() *const volatile r_tsn_cal_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_tsn_cal_base_addr)));
}

pub inline fn ra8_tsn_tscdr() *const volatile u32 {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_tsn_cal_base_addr)));
}

pub const ra8_tsn_cal_t = i32;
pub const k_ra8_tsn_slope_uv_per_c: ra8_tsn_cal_t = 4000;
pub const k_ra8_tsn_ref_temp_degc: ra8_tsn_cal_t = 25;

pub const ra8_tsn_adc_const_t = i32;
pub const k_ra8_tsn_adc_avcc_uv: ra8_tsn_adc_const_t = 3300000;
pub const k_ra8_tsn_adc_full_scale: ra8_tsn_adc_const_t = 4096;
pub const k_ra8_tsn_uv_per_mv: ra8_tsn_adc_const_t = 1000;
