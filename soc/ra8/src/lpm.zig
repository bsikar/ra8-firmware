//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `lpm` peripheral register definitions and MMIO accessors.

pub const ra8_lpm_addr_t = usize;
pub const k_ra8_lpm_sysc_base_addr: ra8_lpm_addr_t = 0x4001E000;
pub const k_ra8_lpm_icu_base_addr: ra8_lpm_addr_t = 0x4000C000;

pub const ra8_lpm_off_t = u16;
pub const k_ra8_lpm_sbycr_off: ra8_lpm_off_t = 0x00C;
pub const k_ra8_lpm_lpscr_off: ra8_lpm_off_t = 0xA90;
pub const k_ra8_lpm_sscr1_off: ra8_lpm_off_t = 0xA98;
pub const k_ra8_lpm_dpsbycr_off: ra8_lpm_off_t = 0xA00;
pub const k_ra8_lpm_opccr_off: ra8_lpm_off_t = 0x0A0;
pub const k_ra8_lpm_prcr_off: ra8_lpm_off_t = 0x3FA;
pub const k_ra8_lpm_pdramscr0_off: ra8_lpm_off_t = 0x140;
pub const k_ra8_lpm_pdramscr1_off: ra8_lpm_off_t = 0x142;
pub const k_ra8_lpm_pll1ldocr_off: ra8_lpm_off_t = 0xB04;
pub const k_ra8_lpm_pll2ldocr_off: ra8_lpm_off_t = 0xB08;
pub const k_ra8_lpm_hocoldocr_off: ra8_lpm_off_t = 0xB0C;
pub const k_ra8_lpm_dpsier0_off: ra8_lpm_off_t = 0xA08;
pub const k_ra8_lpm_dpsier1_off: ra8_lpm_off_t = 0xA0C;
pub const k_ra8_lpm_dpsier2_off: ra8_lpm_off_t = 0xA10;
pub const k_ra8_lpm_dpsier3_off: ra8_lpm_off_t = 0xA14;
pub const k_ra8_lpm_dpsifr0_off: ra8_lpm_off_t = 0xA18;
pub const k_ra8_lpm_dpsifr1_off: ra8_lpm_off_t = 0xA1C;
pub const k_ra8_lpm_dpsifr2_off: ra8_lpm_off_t = 0xA20;
pub const k_ra8_lpm_dpsifr3_off: ra8_lpm_off_t = 0xA24;
pub const k_ra8_lpm_dpsiegr0_off: ra8_lpm_off_t = 0xA28;
pub const k_ra8_lpm_dpsiegr1_off: ra8_lpm_off_t = 0xA2C;
pub const k_ra8_lpm_dpsiegr2_off: ra8_lpm_off_t = 0xA30;
pub const k_ra8_lpm_pdctrgd_off: ra8_lpm_off_t = 0x110;
pub const k_ra8_lpm_mosccr_off: ra8_lpm_off_t = 0x032;
pub const k_ra8_lpm_hococr_off: ra8_lpm_off_t = 0x036;
pub const k_ra8_lpm_mococr_off: ra8_lpm_off_t = 0x038;
pub const k_ra8_lpm_lococr_off: ra8_lpm_off_t = 0x400;
pub const k_ra8_lpm_sosccr_off: ra8_lpm_off_t = 0xC00;
pub const k_ra8_lpm_wupen0_off: ra8_lpm_off_t = 0x1A0;
pub const k_ra8_lpm_wupen1_off: ra8_lpm_off_t = 0x1A4;

pub const ra8_sleep_mode_t = u8;
pub const k_ra8_sleep_mode_sleep: ra8_sleep_mode_t = 0;
pub const k_ra8_sleep_mode_deep_sleep: ra8_sleep_mode_t = 2;
pub const k_ra8_sleep_mode_software_std: ra8_sleep_mode_t = 0x5;
pub const k_ra8_sleep_mode_deep_standby_1: ra8_sleep_mode_t = 0x8;
pub const k_ra8_sleep_mode_deep_standby_2: ra8_sleep_mode_t = 0x9;
pub const k_ra8_sleep_mode_deep_standby_3: ra8_sleep_mode_t = 0xA;

pub const ra8_lpm_sbycr_bits_t = u8;
pub const k_ra8_lpm_sbycr_ope_mask: ra8_lpm_sbycr_bits_t = 0x40;
pub const k_ra8_lpm_sbycr_reset_val: ra8_lpm_sbycr_bits_t = 0x40;

pub const ra8_lpm_dpsbycr_bits_t = u8;
pub const k_ra8_lpm_dpsbycr_dcssmode_shift: ra8_lpm_dpsbycr_bits_t = 2;
pub const k_ra8_lpm_dpsbycr_dcssmode_mask: ra8_lpm_dpsbycr_bits_t = 0x0C;
pub const k_ra8_lpm_dpsbycr_iokeep_mask: ra8_lpm_dpsbycr_bits_t = 0x40;
pub const k_ra8_lpm_dpsbycr_reset_val: ra8_lpm_dpsbycr_bits_t = 0x14;

pub const ra8_lpm_dcssmode_t = u8;
pub const k_ra8_lpm_dcssmode_128us: ra8_lpm_dcssmode_t = 0x1;
pub const k_ra8_lpm_dcssmode_256us: ra8_lpm_dcssmode_t = 0x2;
pub const k_ra8_lpm_dcssmode_512us: ra8_lpm_dcssmode_t = 0x3;

pub const ra8_lpm_sscr1_bits_t = u8;
pub const k_ra8_lpm_sscr1_ss2fr_mask: ra8_lpm_sscr1_bits_t = 0x01;
pub const k_ra8_lpm_sscr1_ss2lp_shift: ra8_lpm_sscr1_bits_t = 2;
pub const k_ra8_lpm_sscr1_ss2lp_mask: ra8_lpm_sscr1_bits_t = 0x0C;

pub const ra8_lpm_sscr1_ss2lp_t = u8;
pub const k_ra8_lpm_ss2lp_default: ra8_lpm_sscr1_ss2lp_t = 0x0;
pub const k_ra8_lpm_ss2lp_low: ra8_lpm_sscr1_ss2lp_t = 0x1;

pub const ra8_lpm_lpscr_bits_t = u8;
pub const k_ra8_lpm_lpscr_lpmd_mask: ra8_lpm_lpscr_bits_t = 0x0F;

pub const ra8_lpm_opccr_bits_t = u8;
pub const k_ra8_lpm_opccr_opcm_mask: ra8_lpm_opccr_bits_t = 0x03;
pub const k_ra8_lpm_opccr_opcmtsf_msk: ra8_lpm_opccr_bits_t = 0x10;

pub const ra8_lpm_prcr_bits_t = u16;
pub const k_ra8_lpm_prcr_key: ra8_lpm_prcr_bits_t = 0xA500;
pub const k_ra8_lpm_prcr_prc0_msk: ra8_lpm_prcr_bits_t = 0x0001;
pub const k_ra8_lpm_prcr_prc1_msk: ra8_lpm_prcr_bits_t = 0x0002;
pub const k_ra8_lpm_prcr_prc2_msk: ra8_lpm_prcr_bits_t = 0x0008;

pub const ra8_lpm_pdramscr0_groups_t = u16;
pub const k_ra8_lpm_pdramscr0_sram0_keep: ra8_lpm_pdramscr0_groups_t = 0x000F;
pub const k_ra8_lpm_pdramscr0_sram1_keep: ra8_lpm_pdramscr0_groups_t = 0x00F0;
pub const k_ra8_lpm_pdramscr0_sram2_keep: ra8_lpm_pdramscr0_groups_t = 0x0F00;
pub const k_ra8_lpm_pdramscr0_sram3_keep: ra8_lpm_pdramscr0_groups_t = 0x1000;
pub const k_ra8_lpm_pdramscr0_all_keep: ra8_lpm_pdramscr0_groups_t = 0x1FFF;
pub const k_ra8_lpm_pdramscr0_writable: ra8_lpm_pdramscr0_groups_t = 0x7FFF;

pub const ra8_lpm_pdramscr1_bits_t = u8;
pub const k_ra8_lpm_pdramscr1_rkeep0_mask: ra8_lpm_pdramscr1_bits_t = 0x01;
pub const k_ra8_lpm_pdramscr1_rkeep1_mask: ra8_lpm_pdramscr1_bits_t = 0x02;

pub const ra8_lpm_ldocr_bits_t = u8;
pub const k_ra8_lpm_ldocr_ldostp_mask: ra8_lpm_ldocr_bits_t = 0x01;
pub const k_ra8_lpm_ldocr_skeep_mask: ra8_lpm_ldocr_bits_t = 0x02;
pub const k_ra8_lpm_ldocr_skeep_shift: ra8_lpm_ldocr_bits_t = 1;

pub const ra8_lpm_ldo_state_t = u8;
pub const k_ra8_lpm_ldo_disabled: ra8_lpm_ldo_state_t = 0;
pub const k_ra8_lpm_ldo_retained: ra8_lpm_ldo_state_t = 1;

pub const ra8_lpm_clock_stop_bits_t = u8;
pub const k_ra8_lpm_clock_stop_mask: ra8_lpm_clock_stop_bits_t = 0x01;

pub const ra8_lpm_pdctr_bits_t = u8;
pub const k_ra8_lpm_pdctr_pdde_mask: ra8_lpm_pdctr_bits_t = 0x01;
pub const k_ra8_lpm_pdctr_pdcsf_mask: ra8_lpm_pdctr_bits_t = 0x40;
pub const k_ra8_lpm_pdctr_pdpgsf_mask: ra8_lpm_pdctr_bits_t = 0x80;

pub const ra8_lpm_dpsier_idx_t = u8;
pub const k_ra8_lpm_dpsier_idx_0: ra8_lpm_dpsier_idx_t = 0;
pub const k_ra8_lpm_dpsier_idx_1: ra8_lpm_dpsier_idx_t = 1;
pub const k_ra8_lpm_dpsier_idx_2: ra8_lpm_dpsier_idx_t = 2;
pub const k_ra8_lpm_dpsier_idx_3: ra8_lpm_dpsier_idx_t = 3;
pub const k_ra8_lpm_dpsier_idx_count: ra8_lpm_dpsier_idx_t = 4;

pub const ra8_lpm_dpsier2_bits_t = u8;
pub const k_ra8_lpm_dpsier2_dpvd1ie_mask: ra8_lpm_dpsier2_bits_t = 0x01;
pub const k_ra8_lpm_dpsier2_dpvd2ie_mask: ra8_lpm_dpsier2_bits_t = 0x02;
pub const k_ra8_lpm_dpsier2_drtciie_mask: ra8_lpm_dpsier2_bits_t = 0x04;
pub const k_ra8_lpm_dpsier2_drtcaie_mask: ra8_lpm_dpsier2_bits_t = 0x08;
pub const k_ra8_lpm_dpsier2_dnmie_mask: ra8_lpm_dpsier2_bits_t = 0x10;

pub const ra8_lpm_dpsier3_bits_t = u8;
pub const k_ra8_lpm_dpsier3_dusbfsie_mask: ra8_lpm_dpsier3_bits_t = 0x01;
pub const k_ra8_lpm_dpsier3_dusbhsie_mask: ra8_lpm_dpsier3_bits_t = 0x02;
pub const k_ra8_lpm_dpsier3_dulpt0ie_mask: ra8_lpm_dpsier3_bits_t = 0x04;
pub const k_ra8_lpm_dpsier3_dulpt1ie_mask: ra8_lpm_dpsier3_bits_t = 0x08;
pub const k_ra8_lpm_dpsier3_diwdtie_mask: ra8_lpm_dpsier3_bits_t = 0x20;
pub const k_ra8_lpm_dpsier3_dsostdie_mask: ra8_lpm_dpsier3_bits_t = 0x40;
pub const k_ra8_lpm_dpsier3_dvbattadie_msk: ra8_lpm_dpsier3_bits_t = 0x80;

pub const ra8_lpm_wupen0_bits_t = u32;
pub const k_ra8_lpm_wupen0_irq0: ra8_lpm_wupen0_bits_t = @as(u32, 1) << 0;
pub const k_ra8_lpm_wupen0_irq1: ra8_lpm_wupen0_bits_t = @as(u32, 1) << 1;
pub const k_ra8_lpm_wupen0_irq2: ra8_lpm_wupen0_bits_t = @as(u32, 1) << 2;
pub const k_ra8_lpm_wupen0_irq3: ra8_lpm_wupen0_bits_t = @as(u32, 1) << 3;
pub const k_ra8_lpm_wupen0_irq4: ra8_lpm_wupen0_bits_t = @as(u32, 1) << 4;
pub const k_ra8_lpm_wupen0_irq5: ra8_lpm_wupen0_bits_t = @as(u32, 1) << 5;
pub const k_ra8_lpm_wupen0_irq6: ra8_lpm_wupen0_bits_t = @as(u32, 1) << 6;
pub const k_ra8_lpm_wupen0_irq7: ra8_lpm_wupen0_bits_t = @as(u32, 1) << 7;
pub const k_ra8_lpm_wupen0_iwdt: ra8_lpm_wupen0_bits_t = @as(u32, 1) << 16;
pub const k_ra8_lpm_wupen0_pvd1: ra8_lpm_wupen0_bits_t = @as(u32, 1) << 18;
pub const k_ra8_lpm_wupen0_pvd2: ra8_lpm_wupen0_bits_t = @as(u32, 1) << 19;
pub const k_ra8_lpm_wupen0_vbatt: ra8_lpm_wupen0_bits_t = @as(u32, 1) << 20;
pub const k_ra8_lpm_wupen0_rtcalm: ra8_lpm_wupen0_bits_t = @as(u32, 1) << 24;
pub const k_ra8_lpm_wupen0_rtcprd: ra8_lpm_wupen0_bits_t = @as(u32, 1) << 25;
pub const k_ra8_lpm_wupen0_usbhs: ra8_lpm_wupen0_bits_t = @as(u32, 1) << 26;
pub const k_ra8_lpm_wupen0_usbfs: ra8_lpm_wupen0_bits_t = @as(u32, 1) << 27;
pub const k_ra8_lpm_wupen0_agt1ud: ra8_lpm_wupen0_bits_t = @as(u32, 1) << 28;
pub const k_ra8_lpm_wupen0_agt1ca: ra8_lpm_wupen0_bits_t = @as(u32, 1) << 29;
pub const k_ra8_lpm_wupen0_agt1cb: ra8_lpm_wupen0_bits_t = @as(u32, 1) << 30;
pub const k_ra8_lpm_wupen0_riic0: ra8_lpm_wupen0_bits_t = @as(u32, 1) << 31;
pub const k_ra8_lpm_wupen0_acmphs0: ra8_lpm_wupen0_bits_t = k_ra8_lpm_wupen0_pvd1;

pub const ra8_lpm_wupen1_bits_t = u32;
pub const k_ra8_lpm_wupen1_comphs0: ra8_lpm_wupen1_bits_t = @as(u32, 1) << 3;
pub const k_ra8_lpm_wupen1_sosc: ra8_lpm_wupen1_bits_t = @as(u32, 1) << 7;
pub const k_ra8_lpm_wupen1_ulpt0u: ra8_lpm_wupen1_bits_t = @as(u32, 1) << 8;
pub const k_ra8_lpm_wupen1_ulpt0a: ra8_lpm_wupen1_bits_t = @as(u32, 1) << 9;
pub const k_ra8_lpm_wupen1_ulpt0b: ra8_lpm_wupen1_bits_t = @as(u32, 1) << 10;
pub const k_ra8_lpm_wupen1_i3c0: ra8_lpm_wupen1_bits_t = @as(u32, 1) << 11;
pub const k_ra8_lpm_wupen1_ulpt1u: ra8_lpm_wupen1_bits_t = @as(u32, 1) << 12;
pub const k_ra8_lpm_wupen1_ulpt1a: ra8_lpm_wupen1_bits_t = @as(u32, 1) << 13;
pub const k_ra8_lpm_wupen1_ulpt1b: ra8_lpm_wupen1_bits_t = @as(u32, 1) << 14;
pub const k_ra8_lpm_wupen1_pdm: ra8_lpm_wupen1_bits_t = @as(u32, 1) << 15;

pub const ra8_lpm_scb_t = usize;
pub const k_ra8_lpm_scb_scr_addr: ra8_lpm_scb_t = 0xE000ED10;

pub const ra8_lpm_scb_field_t = u32;
pub const k_ra8_lpm_scb_scr_sleepdeep: ra8_lpm_scb_field_t = 0x4;

pub inline fn ra8_lpm_scb_scr() *volatile u32 {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_lpm_scb_scr_addr)));
}

pub inline fn ra8_lpm_sysc_reg8(off: ra8_lpm_off_t) *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_lpm_sysc_base_addr + off)));
}

pub inline fn ra8_lpm_sysc_reg16(off: ra8_lpm_off_t) *volatile u16 {
    return @ptrFromInt(@as(usize, (k_ra8_lpm_sysc_base_addr + off)));
}

pub inline fn ra8_lpm_icu_reg32(off: ra8_lpm_off_t) *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_lpm_icu_base_addr + off)));
}
