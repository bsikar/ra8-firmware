//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `lpm` peripheral register definitions and MMIO accessors.

pub const Ra8LpmAddr = usize;
pub const k_ra8_lpm_sysc_base_addr: Ra8LpmAddr = 0x4001E000;
pub const k_ra8_lpm_icu_base_addr: Ra8LpmAddr = 0x4000C000;

pub const Ra8LpmOff = u16;
pub const k_ra8_lpm_sbycr_off: Ra8LpmOff = 0x00C;
pub const k_ra8_lpm_lpscr_off: Ra8LpmOff = 0xA90;
pub const k_ra8_lpm_sscr1_off: Ra8LpmOff = 0xA98;
pub const k_ra8_lpm_dpsbycr_off: Ra8LpmOff = 0xA00;
pub const k_ra8_lpm_opccr_off: Ra8LpmOff = 0x0A0;
pub const k_ra8_lpm_prcr_off: Ra8LpmOff = 0x3FA;
pub const k_ra8_lpm_pdramscr0_off: Ra8LpmOff = 0x140;
pub const k_ra8_lpm_pdramscr1_off: Ra8LpmOff = 0x142;
pub const k_ra8_lpm_pll1ldocr_off: Ra8LpmOff = 0xB04;
pub const k_ra8_lpm_pll2ldocr_off: Ra8LpmOff = 0xB08;
pub const k_ra8_lpm_hocoldocr_off: Ra8LpmOff = 0xB0C;
pub const k_ra8_lpm_dpsier0_off: Ra8LpmOff = 0xA08;
pub const k_ra8_lpm_dpsier1_off: Ra8LpmOff = 0xA0C;
pub const k_ra8_lpm_dpsier2_off: Ra8LpmOff = 0xA10;
pub const k_ra8_lpm_dpsier3_off: Ra8LpmOff = 0xA14;
pub const k_ra8_lpm_dpsifr0_off: Ra8LpmOff = 0xA18;
pub const k_ra8_lpm_dpsifr1_off: Ra8LpmOff = 0xA1C;
pub const k_ra8_lpm_dpsifr2_off: Ra8LpmOff = 0xA20;
pub const k_ra8_lpm_dpsifr3_off: Ra8LpmOff = 0xA24;
pub const k_ra8_lpm_dpsiegr0_off: Ra8LpmOff = 0xA28;
pub const k_ra8_lpm_dpsiegr1_off: Ra8LpmOff = 0xA2C;
pub const k_ra8_lpm_dpsiegr2_off: Ra8LpmOff = 0xA30;
pub const k_ra8_lpm_pdctrgd_off: Ra8LpmOff = 0x110;
pub const k_ra8_lpm_mosccr_off: Ra8LpmOff = 0x032;
pub const k_ra8_lpm_hococr_off: Ra8LpmOff = 0x036;
pub const k_ra8_lpm_mococr_off: Ra8LpmOff = 0x038;
pub const k_ra8_lpm_lococr_off: Ra8LpmOff = 0x400;
pub const k_ra8_lpm_sosccr_off: Ra8LpmOff = 0xC00;
pub const k_ra8_lpm_wupen0_off: Ra8LpmOff = 0x1A0;
pub const k_ra8_lpm_wupen1_off: Ra8LpmOff = 0x1A4;

pub const Ra8SleepMode = u8;
pub const k_ra8_sleep_mode_sleep: Ra8SleepMode = 0;
pub const k_ra8_sleep_mode_deep_sleep: Ra8SleepMode = 2;
pub const k_ra8_sleep_mode_software_std: Ra8SleepMode = 0x5;
pub const k_ra8_sleep_mode_deep_standby_1: Ra8SleepMode = 0x8;
pub const k_ra8_sleep_mode_deep_standby_2: Ra8SleepMode = 0x9;
pub const k_ra8_sleep_mode_deep_standby_3: Ra8SleepMode = 0xA;

pub const Ra8LpmSbycrBits = u8;
pub const k_ra8_lpm_sbycr_ope_mask: Ra8LpmSbycrBits = 0x40;
pub const k_ra8_lpm_sbycr_reset_val: Ra8LpmSbycrBits = 0x40;

pub const Ra8LpmDpsbycrBits = u8;
pub const k_ra8_lpm_dpsbycr_dcssmode_shift: Ra8LpmDpsbycrBits = 2;
pub const k_ra8_lpm_dpsbycr_dcssmode_mask: Ra8LpmDpsbycrBits = 0x0C;
pub const k_ra8_lpm_dpsbycr_iokeep_mask: Ra8LpmDpsbycrBits = 0x40;
pub const k_ra8_lpm_dpsbycr_reset_val: Ra8LpmDpsbycrBits = 0x14;

pub const Ra8LpmDcssmode = u8;
pub const k_ra8_lpm_dcssmode_128us: Ra8LpmDcssmode = 0x1;
pub const k_ra8_lpm_dcssmode_256us: Ra8LpmDcssmode = 0x2;
pub const k_ra8_lpm_dcssmode_512us: Ra8LpmDcssmode = 0x3;

pub const Ra8LpmSscr1Bits = u8;
pub const k_ra8_lpm_sscr1_ss2fr_mask: Ra8LpmSscr1Bits = 0x01;
pub const k_ra8_lpm_sscr1_ss2lp_shift: Ra8LpmSscr1Bits = 2;
pub const k_ra8_lpm_sscr1_ss2lp_mask: Ra8LpmSscr1Bits = 0x0C;

pub const Ra8LpmSscr1Ss2lp = u8;
pub const k_ra8_lpm_ss2lp_default: Ra8LpmSscr1Ss2lp = 0x0;
pub const k_ra8_lpm_ss2lp_low: Ra8LpmSscr1Ss2lp = 0x1;

pub const Ra8LpmLpscrBits = u8;
pub const k_ra8_lpm_lpscr_lpmd_mask: Ra8LpmLpscrBits = 0x0F;

pub const Ra8LpmOpccrBits = u8;
pub const k_ra8_lpm_opccr_opcm_mask: Ra8LpmOpccrBits = 0x03;
pub const k_ra8_lpm_opccr_opcmtsf_msk: Ra8LpmOpccrBits = 0x10;

pub const Ra8LpmPrcrBits = u16;
pub const k_ra8_lpm_prcr_key: Ra8LpmPrcrBits = 0xA500;
pub const k_ra8_lpm_prcr_prc0_msk: Ra8LpmPrcrBits = 0x0001;
pub const k_ra8_lpm_prcr_prc1_msk: Ra8LpmPrcrBits = 0x0002;
pub const k_ra8_lpm_prcr_prc2_msk: Ra8LpmPrcrBits = 0x0008;

pub const Ra8LpmPdramscr0Groups = u16;
pub const k_ra8_lpm_pdramscr0_sram0_keep: Ra8LpmPdramscr0Groups = 0x000F;
pub const k_ra8_lpm_pdramscr0_sram1_keep: Ra8LpmPdramscr0Groups = 0x00F0;
pub const k_ra8_lpm_pdramscr0_sram2_keep: Ra8LpmPdramscr0Groups = 0x0F00;
pub const k_ra8_lpm_pdramscr0_sram3_keep: Ra8LpmPdramscr0Groups = 0x1000;
pub const k_ra8_lpm_pdramscr0_all_keep: Ra8LpmPdramscr0Groups = 0x1FFF;
pub const k_ra8_lpm_pdramscr0_writable: Ra8LpmPdramscr0Groups = 0x7FFF;

pub const Ra8LpmPdramscr1Bits = u8;
pub const k_ra8_lpm_pdramscr1_rkeep0_mask: Ra8LpmPdramscr1Bits = 0x01;
pub const k_ra8_lpm_pdramscr1_rkeep1_mask: Ra8LpmPdramscr1Bits = 0x02;

pub const Ra8LpmLdocrBits = u8;
pub const k_ra8_lpm_ldocr_ldostp_mask: Ra8LpmLdocrBits = 0x01;
pub const k_ra8_lpm_ldocr_skeep_mask: Ra8LpmLdocrBits = 0x02;
pub const k_ra8_lpm_ldocr_skeep_shift: Ra8LpmLdocrBits = 1;

pub const Ra8LpmLdoState = u8;
pub const k_ra8_lpm_ldo_disabled: Ra8LpmLdoState = 0;
pub const k_ra8_lpm_ldo_retained: Ra8LpmLdoState = 1;

pub const Ra8LpmClockStopBits = u8;
pub const k_ra8_lpm_clock_stop_mask: Ra8LpmClockStopBits = 0x01;

pub const Ra8LpmPdctrBits = u8;
pub const k_ra8_lpm_pdctr_pdde_mask: Ra8LpmPdctrBits = 0x01;
pub const k_ra8_lpm_pdctr_pdcsf_mask: Ra8LpmPdctrBits = 0x40;
pub const k_ra8_lpm_pdctr_pdpgsf_mask: Ra8LpmPdctrBits = 0x80;

pub const Ra8LpmDpsierIdx = u8;
pub const k_ra8_lpm_dpsier_idx_0: Ra8LpmDpsierIdx = 0;
pub const k_ra8_lpm_dpsier_idx_1: Ra8LpmDpsierIdx = 1;
pub const k_ra8_lpm_dpsier_idx_2: Ra8LpmDpsierIdx = 2;
pub const k_ra8_lpm_dpsier_idx_3: Ra8LpmDpsierIdx = 3;
pub const k_ra8_lpm_dpsier_idx_count: Ra8LpmDpsierIdx = 4;

pub const Ra8LpmDpsier2Bits = u8;
pub const k_ra8_lpm_dpsier2_dpvd1ie_mask: Ra8LpmDpsier2Bits = 0x01;
pub const k_ra8_lpm_dpsier2_dpvd2ie_mask: Ra8LpmDpsier2Bits = 0x02;
pub const k_ra8_lpm_dpsier2_drtciie_mask: Ra8LpmDpsier2Bits = 0x04;
pub const k_ra8_lpm_dpsier2_drtcaie_mask: Ra8LpmDpsier2Bits = 0x08;
pub const k_ra8_lpm_dpsier2_dnmie_mask: Ra8LpmDpsier2Bits = 0x10;

pub const Ra8LpmDpsier3Bits = u8;
pub const k_ra8_lpm_dpsier3_dusbfsie_mask: Ra8LpmDpsier3Bits = 0x01;
pub const k_ra8_lpm_dpsier3_dusbhsie_mask: Ra8LpmDpsier3Bits = 0x02;
pub const k_ra8_lpm_dpsier3_dulpt0ie_mask: Ra8LpmDpsier3Bits = 0x04;
pub const k_ra8_lpm_dpsier3_dulpt1ie_mask: Ra8LpmDpsier3Bits = 0x08;
pub const k_ra8_lpm_dpsier3_diwdtie_mask: Ra8LpmDpsier3Bits = 0x20;
pub const k_ra8_lpm_dpsier3_dsostdie_mask: Ra8LpmDpsier3Bits = 0x40;
pub const k_ra8_lpm_dpsier3_dvbattadie_msk: Ra8LpmDpsier3Bits = 0x80;

pub const Ra8LpmWupen0Bits = u32;
pub const k_ra8_lpm_wupen0_irq0: Ra8LpmWupen0Bits = @as(u32, 1) << 0;
pub const k_ra8_lpm_wupen0_irq1: Ra8LpmWupen0Bits = @as(u32, 1) << 1;
pub const k_ra8_lpm_wupen0_irq2: Ra8LpmWupen0Bits = @as(u32, 1) << 2;
pub const k_ra8_lpm_wupen0_irq3: Ra8LpmWupen0Bits = @as(u32, 1) << 3;
pub const k_ra8_lpm_wupen0_irq4: Ra8LpmWupen0Bits = @as(u32, 1) << 4;
pub const k_ra8_lpm_wupen0_irq5: Ra8LpmWupen0Bits = @as(u32, 1) << 5;
pub const k_ra8_lpm_wupen0_irq6: Ra8LpmWupen0Bits = @as(u32, 1) << 6;
pub const k_ra8_lpm_wupen0_irq7: Ra8LpmWupen0Bits = @as(u32, 1) << 7;
pub const k_ra8_lpm_wupen0_iwdt: Ra8LpmWupen0Bits = @as(u32, 1) << 16;
pub const k_ra8_lpm_wupen0_pvd1: Ra8LpmWupen0Bits = @as(u32, 1) << 18;
pub const k_ra8_lpm_wupen0_pvd2: Ra8LpmWupen0Bits = @as(u32, 1) << 19;
pub const k_ra8_lpm_wupen0_vbatt: Ra8LpmWupen0Bits = @as(u32, 1) << 20;
pub const k_ra8_lpm_wupen0_rtcalm: Ra8LpmWupen0Bits = @as(u32, 1) << 24;
pub const k_ra8_lpm_wupen0_rtcprd: Ra8LpmWupen0Bits = @as(u32, 1) << 25;
pub const k_ra8_lpm_wupen0_usbhs: Ra8LpmWupen0Bits = @as(u32, 1) << 26;
pub const k_ra8_lpm_wupen0_usbfs: Ra8LpmWupen0Bits = @as(u32, 1) << 27;
pub const k_ra8_lpm_wupen0_agt1ud: Ra8LpmWupen0Bits = @as(u32, 1) << 28;
pub const k_ra8_lpm_wupen0_agt1ca: Ra8LpmWupen0Bits = @as(u32, 1) << 29;
pub const k_ra8_lpm_wupen0_agt1cb: Ra8LpmWupen0Bits = @as(u32, 1) << 30;
pub const k_ra8_lpm_wupen0_riic0: Ra8LpmWupen0Bits = @as(u32, 1) << 31;
pub const k_ra8_lpm_wupen0_acmphs0: Ra8LpmWupen0Bits = k_ra8_lpm_wupen0_pvd1;

pub const Ra8LpmWupen1Bits = u32;
pub const k_ra8_lpm_wupen1_comphs0: Ra8LpmWupen1Bits = @as(u32, 1) << 3;
pub const k_ra8_lpm_wupen1_sosc: Ra8LpmWupen1Bits = @as(u32, 1) << 7;
pub const k_ra8_lpm_wupen1_ulpt0u: Ra8LpmWupen1Bits = @as(u32, 1) << 8;
pub const k_ra8_lpm_wupen1_ulpt0a: Ra8LpmWupen1Bits = @as(u32, 1) << 9;
pub const k_ra8_lpm_wupen1_ulpt0b: Ra8LpmWupen1Bits = @as(u32, 1) << 10;
pub const k_ra8_lpm_wupen1_i3c0: Ra8LpmWupen1Bits = @as(u32, 1) << 11;
pub const k_ra8_lpm_wupen1_ulpt1u: Ra8LpmWupen1Bits = @as(u32, 1) << 12;
pub const k_ra8_lpm_wupen1_ulpt1a: Ra8LpmWupen1Bits = @as(u32, 1) << 13;
pub const k_ra8_lpm_wupen1_ulpt1b: Ra8LpmWupen1Bits = @as(u32, 1) << 14;
pub const k_ra8_lpm_wupen1_pdm: Ra8LpmWupen1Bits = @as(u32, 1) << 15;

pub const Ra8LpmScb = usize;
pub const k_ra8_lpm_scb_scr_addr: Ra8LpmScb = 0xE000ED10;

pub const Ra8LpmScbField = u32;
pub const k_ra8_lpm_scb_scr_sleepdeep: Ra8LpmScbField = 0x4;

pub inline fn ra8_lpm_scb_scr() *volatile u32 {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_lpm_scb_scr_addr)));
}

pub inline fn ra8_lpm_sysc_reg8(off: Ra8LpmOff) *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_lpm_sysc_base_addr + off)));
}

pub inline fn ra8_lpm_sysc_reg16(off: Ra8LpmOff) *volatile u16 {
    return @ptrFromInt(@as(usize, (k_ra8_lpm_sysc_base_addr + off)));
}

pub inline fn ra8_lpm_icu_reg32(off: Ra8LpmOff) *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_lpm_icu_base_addr + off)));
}

// Phase B compat aliases for external callers outside libs/hal.
pub const ra8_lpm_dcssmode_t = Ra8LpmDcssmode;
pub const ra8_lpm_dpsier_idx_t = Ra8LpmDpsierIdx;
pub const ra8_lpm_ldo_state_t = Ra8LpmLdoState;
pub const ra8_lpm_sscr1_ss2lp_t = Ra8LpmSscr1Ss2lp;
pub const ra8_sleep_mode_t = Ra8SleepMode;
