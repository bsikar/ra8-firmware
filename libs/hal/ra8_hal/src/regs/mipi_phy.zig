//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `mipi_phy` peripheral register definitions and MMIO accessors.

pub const glcdc = @import("glcdc.zig");

pub const Ra8MipiPhyBlockOff = u16;
pub const k_ra8_mipi_phy_off_refcr: Ra8MipiPhyBlockOff = 0x000;
pub const k_ra8_mipi_phy_off_plfcr: Ra8MipiPhyBlockOff = 0x004;
pub const k_ra8_mipi_phy_off_plocr: Ra8MipiPhyBlockOff = 0x008;
pub const k_ra8_mipi_phy_off_esccr: Ra8MipiPhyBlockOff = 0x00C;
pub const k_ra8_mipi_phy_off_pwrcr: Ra8MipiPhyBlockOff = 0x010;
pub const k_ra8_mipi_phy_off_sfr: Ra8MipiPhyBlockOff = 0x01C;
pub const k_ra8_mipi_phy_off_ocr: Ra8MipiPhyBlockOff = 0x020;
pub const k_ra8_mipi_phy_off_tim1: Ra8MipiPhyBlockOff = 0x024;
pub const k_ra8_mipi_phy_off_tim2: Ra8MipiPhyBlockOff = 0x028;
pub const k_ra8_mipi_phy_off_tim3: Ra8MipiPhyBlockOff = 0x02C;
pub const k_ra8_mipi_phy_off_tim4: Ra8MipiPhyBlockOff = 0x030;
pub const k_ra8_mipi_phy_off_tim5: Ra8MipiPhyBlockOff = 0x034;
pub const k_ra8_mipi_phy_off_tim6: Ra8MipiPhyBlockOff = 0x038;
pub const k_ra8_mipi_phy_off_mdc: Ra8MipiPhyBlockOff = 0x048;

pub const Ra8MipiPhyPwrcrBit = u32;
pub const k_ra8_mipi_phy_pwrcr_pwrsen: Ra8MipiPhyPwrcrBit = 0x1;

pub const Ra8MipiPhyPlocrBit = u32;
pub const k_ra8_mipi_phy_plocr_pllstp: Ra8MipiPhyPlocrBit = 0x1;

pub const Ra8MipiPhyOcrBit = u32;
pub const k_ra8_mipi_phy_ocr_dphyen: Ra8MipiPhyOcrBit = 0x1;

pub const Ra8MipiPhySfrBit = u32;
pub const k_ra8_mipi_phy_sfr_pwrsf: Ra8MipiPhySfrBit = 0x001;
pub const k_ra8_mipi_phy_sfr_pllsf: Ra8MipiPhySfrBit = 0x100;
pub const k_ra8_mipi_phy_sfr_ready_mask: Ra8MipiPhySfrBit = 0x101;

pub const Ra8MipiPhyMdcBit = u32;
pub const k_ra8_mipi_phy_mdc_hosten: Ra8MipiPhyMdcBit = 0x1;

pub const Ra8MipiPhyRefcrMask = u32;
pub const k_ra8_mipi_phy_refcr_rfreq_mask: Ra8MipiPhyRefcrMask = 0xFF;

pub const Ra8MipiPhyRefcrBias = u8;
pub const k_ra8_mipi_phy_refcr_rfreq_bias: Ra8MipiPhyRefcrBias = 1;

pub const Ra8MipiPhyEsccrMask = u32;
pub const k_ra8_mipi_phy_esccr_escdiv_mask: Ra8MipiPhyEsccrMask = 0x1F;

pub const Ra8MipiPhyTim1Mask = u32;
pub const k_ra8_mipi_phy_tim1_tinit_mask: Ra8MipiPhyTim1Mask = 0x0007FFFF;

pub const Ra8MipiPhyTimByteShift = u8;
pub const k_ra8_mipi_phy_tim_shift_b0: Ra8MipiPhyTimByteShift = 0;
pub const k_ra8_mipi_phy_tim_shift_b1: Ra8MipiPhyTimByteShift = 8;
pub const k_ra8_mipi_phy_tim_shift_b2: Ra8MipiPhyTimByteShift = 16;
pub const k_ra8_mipi_phy_tim_shift_b3: Ra8MipiPhyTimByteShift = 24;

pub const Ra8MipiPhyTimByteMask = u32;
pub const k_ra8_mipi_phy_tim_byte_mask: Ra8MipiPhyTimByteMask = 0xFF;

pub const Ra8MipiPhyTim6Mask = u32;
pub const k_ra8_mipi_phy_tim6_tlpx_mask: Ra8MipiPhyTim6Mask = 0xFF;

pub const Ra8MipiPhyPllFieldShift = u8;
pub const k_ra8_mipi_phy_plfcr_shift_idiv: Ra8MipiPhyPllFieldShift = 0;
pub const k_ra8_mipi_phy_plfcr_shift_nfmul: Ra8MipiPhyPllFieldShift = 8;
pub const k_ra8_mipi_phy_plfcr_shift_pmul: Ra8MipiPhyPllFieldShift = 12;
pub const k_ra8_mipi_phy_plfcr_shift_nmul: Ra8MipiPhyPllFieldShift = 16;

pub const Ra8MipiPhyPllFieldMask = u32;
pub const k_ra8_mipi_phy_plfcr_mask_idiv: Ra8MipiPhyPllFieldMask = 0x003;
pub const k_ra8_mipi_phy_plfcr_mask_nfmul: Ra8MipiPhyPllFieldMask = 0x003;
pub const k_ra8_mipi_phy_plfcr_mask_pmul: Ra8MipiPhyPllFieldMask = 0x003;
pub const k_ra8_mipi_phy_plfcr_mask_nmul: Ra8MipiPhyPllFieldMask = 0x1FF;

pub const Ra8MipiPhyLaneSpeedLimit = u16;
pub const k_ra8_mipi_phy_line_rate_min_mbps: Ra8MipiPhyLaneSpeedLimit = 80;
pub const k_ra8_mipi_phy_line_rate_max_mbps: Ra8MipiPhyLaneSpeedLimit = 720;

pub const Ra8MipiPhyPllBand = u16;
pub const k_ra8_mipi_phy_vco_min_mhz: Ra8MipiPhyPllBand = 960;
pub const k_ra8_mipi_phy_vco_max_mhz: Ra8MipiPhyPllBand = 3000;
pub const k_ra8_mipi_phy_pll_p1_min: Ra8MipiPhyPllBand = 960;
pub const k_ra8_mipi_phy_pll_p1_max: Ra8MipiPhyPllBand = 1440;
pub const k_ra8_mipi_phy_pll_p2_min: Ra8MipiPhyPllBand = 480;
pub const k_ra8_mipi_phy_pll_p2_max: Ra8MipiPhyPllBand = 1440;
pub const k_ra8_mipi_phy_pll_p4_min: Ra8MipiPhyPllBand = 240;
pub const k_ra8_mipi_phy_pll_p4_max: Ra8MipiPhyPllBand = 750;
pub const k_ra8_mipi_phy_pll_p8_min: Ra8MipiPhyPllBand = 120;
pub const k_ra8_mipi_phy_pll_p8_max: Ra8MipiPhyPllBand = 375;

pub const Ra8MipiPhyInputClk = u8;
pub const k_ra8_mipi_phy_mosc_min_mhz: Ra8MipiPhyInputClk = 8;
pub const k_ra8_mipi_phy_mosc_max_mhz: Ra8MipiPhyInputClk = 48;
pub const k_ra8_mipi_phy_pll_in_min_mhz: Ra8MipiPhyInputClk = 8;
pub const k_ra8_mipi_phy_pll_in_max_mhz: Ra8MipiPhyInputClk = 24;
pub const k_ra8_mipi_phy_lp_clk_min_mhz: Ra8MipiPhyInputClk = 2;
pub const k_ra8_mipi_phy_lp_clk_max_mhz: Ra8MipiPhyInputClk = 17;

pub inline fn ra8_mipi_phy_reg32(offset: Ra8MipiPhyBlockOff) *volatile u32 {
    return @ptrFromInt(@as(usize, (glcdc.k_ra8_mipi_phy_base_addr + offset)));
}

// Phase B compat aliases for external callers outside libs/hal.
pub const ra8_mipi_phy_block_off_t = Ra8MipiPhyBlockOff;
