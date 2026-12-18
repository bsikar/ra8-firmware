//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `cgc` peripheral register definitions and MMIO accessors.

pub const ra8_sckdivcr_shift_t = u8;
pub const k_ra8_sckdivcr_pckd_shift: ra8_sckdivcr_shift_t = 0;
pub const k_ra8_sckdivcr_pckc_shift: ra8_sckdivcr_shift_t = 4;
pub const k_ra8_sckdivcr_pckb_shift: ra8_sckdivcr_shift_t = 8;
pub const k_ra8_sckdivcr_pcka_shift: ra8_sckdivcr_shift_t = 12;
pub const k_ra8_sckdivcr_bck_shift: ra8_sckdivcr_shift_t = 16;
pub const k_ra8_sckdivcr_pcke_shift: ra8_sckdivcr_shift_t = 20;
pub const k_ra8_sckdivcr_ick_shift: ra8_sckdivcr_shift_t = 24;
pub const k_ra8_sckdivcr_fck_shift: ra8_sckdivcr_shift_t = 28;

pub const ra8_clock_div_t = u8;
pub const k_ra8_clock_div_1: ra8_clock_div_t = 0x0;
pub const k_ra8_clock_div_2: ra8_clock_div_t = 0x1;
pub const k_ra8_clock_div_4: ra8_clock_div_t = 0x2;
pub const k_ra8_clock_div_8: ra8_clock_div_t = 0x3;
pub const k_ra8_clock_div_16: ra8_clock_div_t = 0x4;
pub const k_ra8_clock_div_32: ra8_clock_div_t = 0x5;
pub const k_ra8_clock_div_64: ra8_clock_div_t = 0x6;

pub const ra8_sckdivcr2_shift_t = u8;
pub const k_ra8_sckdivcr2_cpuclk0_shift: ra8_sckdivcr2_shift_t = 0;
pub const k_ra8_sckdivcr2_cpuclk1_shift: ra8_sckdivcr2_shift_t = 4;
pub const k_ra8_sckdivcr2_npuclk_shift: ra8_sckdivcr2_shift_t = 8;
pub const k_ra8_sckdivcr2_mriclk_shift: ra8_sckdivcr2_shift_t = 12;

pub const ra8_cksel_t = u8;
pub const k_ra8_cksel_hoco: ra8_cksel_t = 0;
pub const k_ra8_cksel_moco: ra8_cksel_t = 1;
pub const k_ra8_cksel_loco: ra8_cksel_t = 2;
pub const k_ra8_cksel_main: ra8_cksel_t = 3;
pub const k_ra8_cksel_subck: ra8_cksel_t = 4;
pub const k_ra8_cksel_pll1: ra8_cksel_t = 5;
pub const k_ra8_cksel_pll2: ra8_cksel_t = 6;

pub const ra8_pllccr_shift_t = u8;
pub const k_ra8_pllccr_shift_plidiv: ra8_pllccr_shift_t = 0;
pub const k_ra8_pllccr_shift_plsrcsel: ra8_pllccr_shift_t = 4;
pub const k_ra8_pllccr_shift_quarters: ra8_pllccr_shift_t = 6;

pub const ra8_pllccr_mask_t = u32;
pub const k_ra8_pllccr_mask_plidiv: ra8_pllccr_mask_t = 0x00000003;
pub const k_ra8_pllccr_mask_quarters: ra8_pllccr_mask_t = 0x000007FF;

pub const ra8_plidiv_t = u8;
pub const k_ra8_plidiv_div1: ra8_plidiv_t = 0;
pub const k_ra8_plidiv_div2: ra8_plidiv_t = 1;
pub const k_ra8_plidiv_div3: ra8_plidiv_t = 2;

pub const ra8_plsrcsel_t = u8;
pub const k_ra8_plsrcsel_main: ra8_plsrcsel_t = 0;
pub const k_ra8_plsrcsel_hoco: ra8_plsrcsel_t = 1;

pub const ra8_pllccr2_shift_t = u8;
pub const k_ra8_pllccr2_shift_plodivp: ra8_pllccr2_shift_t = 0;
pub const k_ra8_pllccr2_shift_plodivq: ra8_pllccr2_shift_t = 4;
pub const k_ra8_pllccr2_shift_plodivr: ra8_pllccr2_shift_t = 8;

pub const ra8_plodiv_t = u8;
pub const k_ra8_plodiv_div2: ra8_plodiv_t = 1;
pub const k_ra8_plodiv_div3: ra8_plodiv_t = 2;
pub const k_ra8_plodiv_div4: ra8_plodiv_t = 3;
pub const k_ra8_plodiv_div5: ra8_plodiv_t = 4;
pub const k_ra8_plodiv_div6: ra8_plodiv_t = 5;
pub const k_ra8_plodiv_div8: ra8_plodiv_t = 7;
pub const k_ra8_plodiv_div9: ra8_plodiv_t = 8;
pub const k_ra8_plodiv_div16: ra8_plodiv_t = 15;

pub const ra8_pll2cr_val_t = u8;
pub const k_ra8_pll2cr_run: ra8_pll2cr_val_t = 0x00;
pub const k_ra8_pll2cr_stop: ra8_pll2cr_val_t = 0x01;

pub const ra8_pll2ccr_mask_t = u32;
pub const k_ra8_pll2ccr_mask_plidiv: ra8_pll2ccr_mask_t = 0x00000003;
pub const k_ra8_pll2ccr_mask_quarters: ra8_pll2ccr_mask_t = 0x000007FF;

pub const ra8_hococr_bit_t = u8;
pub const k_ra8_hococr_hcstp: ra8_hococr_bit_t = 0;

pub const ra8_moscwtcr_val_t = u8;
pub const k_ra8_moscwtcr_2_to_16_cycles: ra8_moscwtcr_val_t = 0x09;
