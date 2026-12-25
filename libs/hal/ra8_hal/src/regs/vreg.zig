//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `vreg` peripheral register definitions and MMIO accessors.

pub const ra8_vreg_addr_t = usize;
pub const k_ra8_vreg_sysc_base_addr: ra8_vreg_addr_t = 0x4001E000;

pub const ra8_vreg_off_t = usize;
pub const k_ra8_vreg_off_dcdcctl: ra8_vreg_off_t = 0x440;
pub const k_ra8_vreg_off_vccsel: ra8_vreg_off_t = 0x441;
pub const k_ra8_vreg_off_lvocr: ra8_vreg_off_t = 0xAB0;

pub const ra8_vreg_dcdcctl_bit_t = u8;
pub const k_ra8_vreg_bit_dcdcon: ra8_vreg_dcdcctl_bit_t = 0;
pub const k_ra8_vreg_bit_ocpen: ra8_vreg_dcdcctl_bit_t = 1;
pub const k_ra8_vreg_bit_stopza: ra8_vreg_dcdcctl_bit_t = 4;
pub const k_ra8_vreg_bit_lcboost: ra8_vreg_dcdcctl_bit_t = 5;
pub const k_ra8_vreg_bit_fst: ra8_vreg_dcdcctl_bit_t = 6;
pub const k_ra8_vreg_bit_pd: ra8_vreg_dcdcctl_bit_t = 7;

pub const ra8_vreg_dcdcctl_mask_t = u8;
pub const k_ra8_vreg_mask_dcdcon: ra8_vreg_dcdcctl_mask_t = 0x01;
pub const k_ra8_vreg_mask_ocpen: ra8_vreg_dcdcctl_mask_t = 0x02;
pub const k_ra8_vreg_mask_stopza: ra8_vreg_dcdcctl_mask_t = 0x10;
pub const k_ra8_vreg_mask_lcboost: ra8_vreg_dcdcctl_mask_t = 0x20;
pub const k_ra8_vreg_mask_fst: ra8_vreg_dcdcctl_mask_t = 0x40;
pub const k_ra8_vreg_mask_pd: ra8_vreg_dcdcctl_mask_t = 0x80;
pub const k_ra8_vreg_mask_dcdcctl_all: ra8_vreg_dcdcctl_mask_t = 0xF3;

pub const ra8_vreg_dcdcctl_step_t = u8;
pub const k_ra8_vreg_dcdc_step_lp_vref: ra8_vreg_dcdcctl_step_t = 0x10;
pub const k_ra8_vreg_dcdc_step_dcdc_on: ra8_vreg_dcdcctl_step_t = 0x11;
pub const k_ra8_vreg_dcdc_step_with_ocp: ra8_vreg_dcdcctl_step_t = 0x13;
pub const k_ra8_vreg_dcdc_step_fast_on: ra8_vreg_dcdcctl_step_t = 0x53;

pub const ra8_vreg_vccsel_t = u8;
pub const k_ra8_vreg_vccsel_2v4_to_2v7: ra8_vreg_vccsel_t = 0;
pub const k_ra8_vreg_vccsel_2v7_to_3v0: ra8_vreg_vccsel_t = 1;
pub const k_ra8_vreg_vccsel_3v0_to_3v6: ra8_vreg_vccsel_t = 2;
pub const k_ra8_vreg_vccsel_mask: ra8_vreg_vccsel_t = 3;

pub const ra8_vreg_lvocr_mask_t = u8;
pub const k_ra8_vreg_mask_lvo0e: ra8_vreg_lvocr_mask_t = 0x01;
pub const k_ra8_vreg_mask_lvo1e: ra8_vreg_lvocr_mask_t = 0x02;
pub const k_ra8_vreg_mask_lvo_all: ra8_vreg_lvocr_mask_t = 0x03;

pub const ra8_vreg_timing_us_t = u16;
pub const k_ra8_vreg_delay_iobuf_us: ra8_vreg_timing_us_t = 10;
pub const k_ra8_vreg_delay_vref_us: ra8_vreg_timing_us_t = 10;
pub const k_ra8_vreg_delay_dcdc_us: ra8_vreg_timing_us_t = 2;
pub const k_ra8_vreg_delay_ldo_us: ra8_vreg_timing_us_t = 60;
pub const k_ra8_vreg_delay_fast_us: ra8_vreg_timing_us_t = 22;

pub inline fn ra8_vreg_dcdcctl() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_vreg_sysc_base_addr + k_ra8_vreg_off_dcdcctl)));
}

pub inline fn ra8_vreg_vccsel() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_vreg_sysc_base_addr + k_ra8_vreg_off_vccsel)));
}

pub inline fn ra8_vreg_lvocr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_vreg_sysc_base_addr + k_ra8_vreg_off_lvocr)));
}
