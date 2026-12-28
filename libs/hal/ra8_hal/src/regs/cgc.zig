//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `cgc` peripheral register definitions and MMIO accessors.

pub const Ra8SckdivcrShift = u8;
pub const k_ra8_sckdivcr_pckd_shift: Ra8SckdivcrShift = 0;
pub const k_ra8_sckdivcr_pckc_shift: Ra8SckdivcrShift = 4;
pub const k_ra8_sckdivcr_pckb_shift: Ra8SckdivcrShift = 8;
pub const k_ra8_sckdivcr_pcka_shift: Ra8SckdivcrShift = 12;
pub const k_ra8_sckdivcr_bck_shift: Ra8SckdivcrShift = 16;
pub const k_ra8_sckdivcr_pcke_shift: Ra8SckdivcrShift = 20;
pub const k_ra8_sckdivcr_ick_shift: Ra8SckdivcrShift = 24;
pub const k_ra8_sckdivcr_fck_shift: Ra8SckdivcrShift = 28;

pub const Ra8ClockDiv = u8;
pub const k_ra8_clock_div_1: Ra8ClockDiv = 0x0;
pub const k_ra8_clock_div_2: Ra8ClockDiv = 0x1;
pub const k_ra8_clock_div_4: Ra8ClockDiv = 0x2;
pub const k_ra8_clock_div_8: Ra8ClockDiv = 0x3;
pub const k_ra8_clock_div_16: Ra8ClockDiv = 0x4;
pub const k_ra8_clock_div_32: Ra8ClockDiv = 0x5;
pub const k_ra8_clock_div_64: Ra8ClockDiv = 0x6;

pub const Ra8Sckdivcr2Shift = u8;
pub const k_ra8_sckdivcr2_cpuclk0_shift: Ra8Sckdivcr2Shift = 0;
pub const k_ra8_sckdivcr2_cpuclk1_shift: Ra8Sckdivcr2Shift = 4;
pub const k_ra8_sckdivcr2_npuclk_shift: Ra8Sckdivcr2Shift = 8;
pub const k_ra8_sckdivcr2_mriclk_shift: Ra8Sckdivcr2Shift = 12;

pub const Ra8Cksel = u8;
pub const k_ra8_cksel_hoco: Ra8Cksel = 0;
pub const k_ra8_cksel_moco: Ra8Cksel = 1;
pub const k_ra8_cksel_loco: Ra8Cksel = 2;
pub const k_ra8_cksel_main: Ra8Cksel = 3;
pub const k_ra8_cksel_subck: Ra8Cksel = 4;
pub const k_ra8_cksel_pll1: Ra8Cksel = 5;
pub const k_ra8_cksel_pll2: Ra8Cksel = 6;

pub const Ra8PllccrShift = u8;
pub const k_ra8_pllccr_shift_plidiv: Ra8PllccrShift = 0;
pub const k_ra8_pllccr_shift_plsrcsel: Ra8PllccrShift = 4;
pub const k_ra8_pllccr_shift_quarters: Ra8PllccrShift = 6;

pub const Ra8PllccrMask = u32;
pub const k_ra8_pllccr_mask_plidiv: Ra8PllccrMask = 0x00000003;
pub const k_ra8_pllccr_mask_quarters: Ra8PllccrMask = 0x000007FF;

pub const Ra8Plidiv = u8;
pub const k_ra8_plidiv_div1: Ra8Plidiv = 0;
pub const k_ra8_plidiv_div2: Ra8Plidiv = 1;
pub const k_ra8_plidiv_div3: Ra8Plidiv = 2;

pub const Ra8Plsrcsel = u8;
pub const k_ra8_plsrcsel_main: Ra8Plsrcsel = 0;
pub const k_ra8_plsrcsel_hoco: Ra8Plsrcsel = 1;

pub const Ra8Pllccr2Shift = u8;
pub const k_ra8_pllccr2_shift_plodivp: Ra8Pllccr2Shift = 0;
pub const k_ra8_pllccr2_shift_plodivq: Ra8Pllccr2Shift = 4;
pub const k_ra8_pllccr2_shift_plodivr: Ra8Pllccr2Shift = 8;

pub const Ra8Plodiv = u8;
pub const k_ra8_plodiv_div2: Ra8Plodiv = 1;
pub const k_ra8_plodiv_div3: Ra8Plodiv = 2;
pub const k_ra8_plodiv_div4: Ra8Plodiv = 3;
pub const k_ra8_plodiv_div5: Ra8Plodiv = 4;
pub const k_ra8_plodiv_div6: Ra8Plodiv = 5;
pub const k_ra8_plodiv_div8: Ra8Plodiv = 7;
pub const k_ra8_plodiv_div9: Ra8Plodiv = 8;
pub const k_ra8_plodiv_div16: Ra8Plodiv = 15;

pub const Ra8Pll2crVal = u8;
pub const k_ra8_pll2cr_run: Ra8Pll2crVal = 0x00;
pub const k_ra8_pll2cr_stop: Ra8Pll2crVal = 0x01;

pub const Ra8Pll2ccrMask = u32;
pub const k_ra8_pll2ccr_mask_plidiv: Ra8Pll2ccrMask = 0x00000003;
pub const k_ra8_pll2ccr_mask_quarters: Ra8Pll2ccrMask = 0x000007FF;

pub const Ra8HococrBit = u8;
pub const k_ra8_hococr_hcstp: Ra8HococrBit = 0;

pub const Ra8MoscwtcrVal = u8;
pub const k_ra8_moscwtcr_2_to_16_cycles: Ra8MoscwtcrVal = 0x09;

// Phase B compat aliases for external callers outside libs/hal.
pub const ra8_plodiv_t = Ra8Plodiv;
