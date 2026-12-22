//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `mipi_phy` peripheral register definitions and MMIO accessors.

pub const glcdc = @import("glcdc.zig");

pub const ra8_mipi_phy_block_off_t = u16;
pub const k_ra8_mipi_phy_off_refcr: ra8_mipi_phy_block_off_t = 0x000;
pub const k_ra8_mipi_phy_off_plfcr: ra8_mipi_phy_block_off_t = 0x004;
pub const k_ra8_mipi_phy_off_plocr: ra8_mipi_phy_block_off_t = 0x008;
pub const k_ra8_mipi_phy_off_esccr: ra8_mipi_phy_block_off_t = 0x00C;
pub const k_ra8_mipi_phy_off_pwrcr: ra8_mipi_phy_block_off_t = 0x010;
pub const k_ra8_mipi_phy_off_sfr: ra8_mipi_phy_block_off_t = 0x01C;
pub const k_ra8_mipi_phy_off_ocr: ra8_mipi_phy_block_off_t = 0x020;
pub const k_ra8_mipi_phy_off_tim1: ra8_mipi_phy_block_off_t = 0x024;
pub const k_ra8_mipi_phy_off_tim2: ra8_mipi_phy_block_off_t = 0x028;
pub const k_ra8_mipi_phy_off_tim3: ra8_mipi_phy_block_off_t = 0x02C;
pub const k_ra8_mipi_phy_off_tim4: ra8_mipi_phy_block_off_t = 0x030;
pub const k_ra8_mipi_phy_off_tim5: ra8_mipi_phy_block_off_t = 0x034;
pub const k_ra8_mipi_phy_off_tim6: ra8_mipi_phy_block_off_t = 0x038;
pub const k_ra8_mipi_phy_off_mdc: ra8_mipi_phy_block_off_t = 0x048;

pub const ra8_mipi_phy_pwrcr_bit_t = u32;
pub const k_ra8_mipi_phy_pwrcr_pwrsen: ra8_mipi_phy_pwrcr_bit_t = 0x1;

pub const ra8_mipi_phy_plocr_bit_t = u32;
pub const k_ra8_mipi_phy_plocr_pllstp: ra8_mipi_phy_plocr_bit_t = 0x1;

pub const ra8_mipi_phy_ocr_bit_t = u32;
pub const k_ra8_mipi_phy_ocr_dphyen: ra8_mipi_phy_ocr_bit_t = 0x1;

pub const ra8_mipi_phy_sfr_bit_t = u32;
pub const k_ra8_mipi_phy_sfr_pwrsf: ra8_mipi_phy_sfr_bit_t = 0x001;
pub const k_ra8_mipi_phy_sfr_pllsf: ra8_mipi_phy_sfr_bit_t = 0x100;
pub const k_ra8_mipi_phy_sfr_ready_mask: ra8_mipi_phy_sfr_bit_t = 0x101;

pub const ra8_mipi_phy_mdc_bit_t = u32;
pub const k_ra8_mipi_phy_mdc_hosten: ra8_mipi_phy_mdc_bit_t = 0x1;

pub const ra8_mipi_phy_refcr_mask_t = u32;
pub const k_ra8_mipi_phy_refcr_rfreq_mask: ra8_mipi_phy_refcr_mask_t = 0xFF;

pub const ra8_mipi_phy_refcr_bias_t = u8;
pub const k_ra8_mipi_phy_refcr_rfreq_bias: ra8_mipi_phy_refcr_bias_t = 1;

pub const ra8_mipi_phy_esccr_mask_t = u32;
pub const k_ra8_mipi_phy_esccr_escdiv_mask: ra8_mipi_phy_esccr_mask_t = 0x1F;

pub const ra8_mipi_phy_tim1_mask_t = u32;
pub const k_ra8_mipi_phy_tim1_tinit_mask: ra8_mipi_phy_tim1_mask_t = 0x0007FFFF;

pub const ra8_mipi_phy_tim_byte_shift_t = u8;
pub const k_ra8_mipi_phy_tim_shift_b0: ra8_mipi_phy_tim_byte_shift_t = 0;
pub const k_ra8_mipi_phy_tim_shift_b1: ra8_mipi_phy_tim_byte_shift_t = 8;
pub const k_ra8_mipi_phy_tim_shift_b2: ra8_mipi_phy_tim_byte_shift_t = 16;
pub const k_ra8_mipi_phy_tim_shift_b3: ra8_mipi_phy_tim_byte_shift_t = 24;

pub const ra8_mipi_phy_tim_byte_mask_t = u32;
pub const k_ra8_mipi_phy_tim_byte_mask: ra8_mipi_phy_tim_byte_mask_t = 0xFF;

pub const ra8_mipi_phy_tim6_mask_t = u32;
pub const k_ra8_mipi_phy_tim6_tlpx_mask: ra8_mipi_phy_tim6_mask_t = 0xFF;

pub const ra8_mipi_phy_pll_field_shift_t = u8;
pub const k_ra8_mipi_phy_plfcr_shift_idiv: ra8_mipi_phy_pll_field_shift_t = 0;
pub const k_ra8_mipi_phy_plfcr_shift_nfmul: ra8_mipi_phy_pll_field_shift_t = 8;
pub const k_ra8_mipi_phy_plfcr_shift_pmul: ra8_mipi_phy_pll_field_shift_t = 12;
pub const k_ra8_mipi_phy_plfcr_shift_nmul: ra8_mipi_phy_pll_field_shift_t = 16;

pub const ra8_mipi_phy_pll_field_mask_t = u32;
pub const k_ra8_mipi_phy_plfcr_mask_idiv: ra8_mipi_phy_pll_field_mask_t = 0x003;
pub const k_ra8_mipi_phy_plfcr_mask_nfmul: ra8_mipi_phy_pll_field_mask_t = 0x003;
pub const k_ra8_mipi_phy_plfcr_mask_pmul: ra8_mipi_phy_pll_field_mask_t = 0x003;
pub const k_ra8_mipi_phy_plfcr_mask_nmul: ra8_mipi_phy_pll_field_mask_t = 0x1FF;

pub const ra8_mipi_phy_lane_speed_limit_t = u16;
pub const k_ra8_mipi_phy_line_rate_min_mbps: ra8_mipi_phy_lane_speed_limit_t = 80;
pub const k_ra8_mipi_phy_line_rate_max_mbps: ra8_mipi_phy_lane_speed_limit_t = 720;

pub const ra8_mipi_phy_pll_band_t = u16;
pub const k_ra8_mipi_phy_vco_min_mhz: ra8_mipi_phy_pll_band_t = 960;
pub const k_ra8_mipi_phy_vco_max_mhz: ra8_mipi_phy_pll_band_t = 3000;
pub const k_ra8_mipi_phy_pll_p1_min: ra8_mipi_phy_pll_band_t = 960;
pub const k_ra8_mipi_phy_pll_p1_max: ra8_mipi_phy_pll_band_t = 1440;
pub const k_ra8_mipi_phy_pll_p2_min: ra8_mipi_phy_pll_band_t = 480;
pub const k_ra8_mipi_phy_pll_p2_max: ra8_mipi_phy_pll_band_t = 1440;
pub const k_ra8_mipi_phy_pll_p4_min: ra8_mipi_phy_pll_band_t = 240;
pub const k_ra8_mipi_phy_pll_p4_max: ra8_mipi_phy_pll_band_t = 750;
pub const k_ra8_mipi_phy_pll_p8_min: ra8_mipi_phy_pll_band_t = 120;
pub const k_ra8_mipi_phy_pll_p8_max: ra8_mipi_phy_pll_band_t = 375;

pub const ra8_mipi_phy_input_clk_t = u8;
pub const k_ra8_mipi_phy_mosc_min_mhz: ra8_mipi_phy_input_clk_t = 8;
pub const k_ra8_mipi_phy_mosc_max_mhz: ra8_mipi_phy_input_clk_t = 48;
pub const k_ra8_mipi_phy_pll_in_min_mhz: ra8_mipi_phy_input_clk_t = 8;
pub const k_ra8_mipi_phy_pll_in_max_mhz: ra8_mipi_phy_input_clk_t = 24;
pub const k_ra8_mipi_phy_lp_clk_min_mhz: ra8_mipi_phy_input_clk_t = 2;
pub const k_ra8_mipi_phy_lp_clk_max_mhz: ra8_mipi_phy_input_clk_t = 17;

pub inline fn ra8_mipi_phy_reg32(offset: ra8_mipi_phy_block_off_t) *volatile u32 {
    return @ptrFromInt(@as(usize, (glcdc.k_ra8_mipi_phy_base_addr + offset)));
}
