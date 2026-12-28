//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `reset` peripheral register definitions and MMIO accessors.

pub const Ra8ResetAddr = usize;
pub const k_ra8_reset_sysc_base_addr: Ra8ResetAddr = 0x4001E000;
pub const k_ra8_reset_scb_aircr_addr: Ra8ResetAddr = 0xE000ED0C;

pub const Ra8ResetOffset = u16;
pub const k_ra8_reset_off_rstsr1: Ra8ResetOffset = 0x0C0;
pub const k_ra8_reset_off_prcr: Ra8ResetOffset = 0x3FA;
pub const k_ra8_reset_off_rstsar: Ra8ResetOffset = 0x3C4;
pub const k_ra8_reset_off_rstsr0: Ra8ResetOffset = 0xA40;
pub const k_ra8_reset_off_rstsr2: Ra8ResetOffset = 0xA44;
pub const k_ra8_reset_off_rstsr3: Ra8ResetOffset = 0xA48;
pub const k_ra8_reset_off_syrstmsk0: Ra8ResetOffset = 0xAD0;
pub const k_ra8_reset_off_syrstmsk1: Ra8ResetOffset = 0xAD4;
pub const k_ra8_reset_off_syrstmsk2: Ra8ResetOffset = 0xAD8;
pub const k_ra8_reset_off_temprcr: Ra8ResetOffset = 0xADC;
pub const k_ra8_reset_off_temprlr: Ra8ResetOffset = 0xAE0;

pub const Ra8ResetPrcrBits = u16;
pub const k_ra8_reset_prcr_key: Ra8ResetPrcrBits = 0xA500;
pub const k_ra8_reset_prcr_prc5_msk: Ra8ResetPrcrBits = 0x0020;
pub const k_ra8_reset_prcr_pr_bits_msk: Ra8ResetPrcrBits = 0x00FF;

pub const Ra8ResetSyrstmsk0Bits = u8;
pub const k_ra8_reset_syrstmsk0_iwdt_msk: Ra8ResetSyrstmsk0Bits = 0x01;
pub const k_ra8_reset_syrstmsk0_wdt0_msk: Ra8ResetSyrstmsk0Bits = 0x02;
pub const k_ra8_reset_syrstmsk0_sw_msk: Ra8ResetSyrstmsk0Bits = 0x04;
pub const k_ra8_reset_syrstmsk0_clu0_msk: Ra8ResetSyrstmsk0Bits = 0x10;
pub const k_ra8_reset_syrstmsk0_lm0_msk: Ra8ResetSyrstmsk0Bits = 0x20;
pub const k_ra8_reset_syrstmsk0_cm_msk: Ra8ResetSyrstmsk0Bits = 0x40;
pub const k_ra8_reset_syrstmsk0_bus_msk: Ra8ResetSyrstmsk0Bits = 0x80;

pub const Ra8ResetSyrstmsk1Bits = u8;
pub const k_ra8_reset_syrstmsk1_wdt1_msk: Ra8ResetSyrstmsk1Bits = 0x02;
pub const k_ra8_reset_syrstmsk1_clu1_msk: Ra8ResetSyrstmsk1Bits = 0x10;
pub const k_ra8_reset_syrstmsk1_lm1_msk: Ra8ResetSyrstmsk1Bits = 0x20;

pub const Ra8ResetSyrstmsk2Bits = u8;
pub const k_ra8_reset_syrstmsk2_pvd1_msk: Ra8ResetSyrstmsk2Bits = 0x01;
pub const k_ra8_reset_syrstmsk2_pvd2_msk: Ra8ResetSyrstmsk2Bits = 0x02;

pub const Ra8ResetTemprcrBits = u8;
pub const k_ra8_reset_temprcr_tempren_msk: Ra8ResetTemprcrBits = 0x01;
pub const k_ra8_reset_temprcr_tsnen_msk: Ra8ResetTemprcrBits = 0x02;
pub const k_ra8_reset_temprcr_cmpen_msk: Ra8ResetTemprcrBits = 0x04;
pub const k_ra8_reset_temprcr_tsnkeep_msk: Ra8ResetTemprcrBits = 0x08;

pub const Ra8ResetTemprlrBits = u8;
pub const k_ra8_reset_temprlr_lock_msk: Ra8ResetTemprlrBits = 0x01;

pub const Ra8Rstsr0Bits = u8;
pub const k_ra8_reset_rstsr0_porf_pos: Ra8Rstsr0Bits = 0;
pub const k_ra8_reset_rstsr0_lvd0rf_pos: Ra8Rstsr0Bits = 1;
pub const k_ra8_reset_rstsr0_lvd1rf_pos: Ra8Rstsr0Bits = 2;
pub const k_ra8_reset_rstsr0_lvd2rf_pos: Ra8Rstsr0Bits = 3;
pub const k_ra8_reset_rstsr0_lvd4rf_pos: Ra8Rstsr0Bits = 5;
pub const k_ra8_reset_rstsr0_lvd5rf_pos: Ra8Rstsr0Bits = 6;
pub const k_ra8_reset_rstsr0_dpsrstf_pos: Ra8Rstsr0Bits = 7;
pub const k_ra8_reset_rstsr0_porf_msk: Ra8Rstsr0Bits = 0x01;
pub const k_ra8_reset_rstsr0_lvd0rf_msk: Ra8Rstsr0Bits = 0x02;
pub const k_ra8_reset_rstsr0_lvd1rf_msk: Ra8Rstsr0Bits = 0x04;
pub const k_ra8_reset_rstsr0_lvd2rf_msk: Ra8Rstsr0Bits = 0x08;
pub const k_ra8_reset_rstsr0_lvd4rf_msk: Ra8Rstsr0Bits = 0x20;
pub const k_ra8_reset_rstsr0_lvd5rf_msk: Ra8Rstsr0Bits = 0x40;
pub const k_ra8_reset_rstsr0_dpsrstf_msk: Ra8Rstsr0Bits = 0x80;

pub const Ra8Rstsr1Bits = u32;
pub const k_ra8_reset_rstsr1_iwdtrf_pos: Ra8Rstsr1Bits = 0;
pub const k_ra8_reset_rstsr1_wdtrf_pos: Ra8Rstsr1Bits = 1;
pub const k_ra8_reset_rstsr1_swrf_pos: Ra8Rstsr1Bits = 2;
pub const k_ra8_reset_rstsr1_clurf_pos: Ra8Rstsr1Bits = 4;
pub const k_ra8_reset_rstsr1_lm0rf_pos: Ra8Rstsr1Bits = 5;
pub const k_ra8_reset_rstsr1_bussrf_pos: Ra8Rstsr1Bits = 10;
pub const k_ra8_reset_rstsr1_cmrf_pos: Ra8Rstsr1Bits = 14;
pub const k_ra8_reset_rstsr1_wdt1rf_pos: Ra8Rstsr1Bits = 17;
pub const k_ra8_reset_rstsr1_clu1rf_pos: Ra8Rstsr1Bits = 20;
pub const k_ra8_reset_rstsr1_lm1rf_pos: Ra8Rstsr1Bits = 21;
pub const k_ra8_reset_rstsr1_nwrf_pos: Ra8Rstsr1Bits = 22;
pub const k_ra8_reset_rstsr1_iwdtrf_msk: Ra8Rstsr1Bits = 0x00000001;
pub const k_ra8_reset_rstsr1_wdtrf_msk: Ra8Rstsr1Bits = 0x00000002;
pub const k_ra8_reset_rstsr1_swrf_msk: Ra8Rstsr1Bits = 0x00000004;
pub const k_ra8_reset_rstsr1_clurf_msk: Ra8Rstsr1Bits = 0x00000010;
pub const k_ra8_reset_rstsr1_lm0rf_msk: Ra8Rstsr1Bits = 0x00000020;
pub const k_ra8_reset_rstsr1_bussrf_msk: Ra8Rstsr1Bits = 0x00000400;
pub const k_ra8_reset_rstsr1_cmrf_msk: Ra8Rstsr1Bits = 0x00004000;
pub const k_ra8_reset_rstsr1_wdt1rf_msk: Ra8Rstsr1Bits = 0x00020000;
pub const k_ra8_reset_rstsr1_clu1rf_msk: Ra8Rstsr1Bits = 0x00100000;
pub const k_ra8_reset_rstsr1_lm1rf_msk: Ra8Rstsr1Bits = 0x00200000;
pub const k_ra8_reset_rstsr1_nwrf_msk: Ra8Rstsr1Bits = 0x00400000;

pub const Ra8Rstsr2Bits = u8;
pub const k_ra8_reset_rstsr2_cwsf_pos: Ra8Rstsr2Bits = 0;
pub const k_ra8_reset_rstsr2_cwsf_msk: Ra8Rstsr2Bits = 0x01;

pub const Ra8Rstsr3Bits = u8;
pub const k_ra8_reset_rstsr3_cvmrf_pos: Ra8Rstsr3Bits = 0;
pub const k_ra8_reset_rstsr3_ocprf_pos: Ra8Rstsr3Bits = 4;
pub const k_ra8_reset_rstsr3_temprf_pos: Ra8Rstsr3Bits = 7;
pub const k_ra8_reset_rstsr3_cvmrf_msk: Ra8Rstsr3Bits = 0x01;
pub const k_ra8_reset_rstsr3_ocprf_msk: Ra8Rstsr3Bits = 0x10;
pub const k_ra8_reset_rstsr3_temprf_msk: Ra8Rstsr3Bits = 0x80;

pub const Ra8RstsarBits = u32;
pub const k_ra8_reset_rstsar_nonsec0_pos: Ra8RstsarBits = 0;
pub const k_ra8_reset_rstsar_nonsec1_pos: Ra8RstsarBits = 1;
pub const k_ra8_reset_rstsar_nonsec2_pos: Ra8RstsarBits = 2;
pub const k_ra8_reset_rstsar_nonsec3_pos: Ra8RstsarBits = 3;
pub const k_ra8_reset_rstsar_nonsec4_pos: Ra8RstsarBits = 4;
pub const k_ra8_reset_rstsar_field_msk: Ra8RstsarBits = 0x0000001F;

pub const Ra8ResetAircr = u32;
pub const k_ra8_reset_aircr_vectkey_pos: Ra8ResetAircr = 16;
pub const k_ra8_reset_aircr_vectkey_value: Ra8ResetAircr = 0x05FA;
pub const k_ra8_reset_aircr_sysresetreq_pos: Ra8ResetAircr = 2;
pub const k_ra8_reset_aircr_sysresetreq_msk: Ra8ResetAircr = 0x00000004;

pub inline fn ra8_reset_rstsr0() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_reset_sysc_base_addr + k_ra8_reset_off_rstsr0)));
}

pub inline fn ra8_reset_rstsr1() *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_reset_sysc_base_addr + k_ra8_reset_off_rstsr1)));
}

pub inline fn ra8_reset_rstsr2() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_reset_sysc_base_addr + k_ra8_reset_off_rstsr2)));
}

pub inline fn ra8_reset_rstsr3() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_reset_sysc_base_addr + k_ra8_reset_off_rstsr3)));
}

pub inline fn ra8_reset_rstsar() *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_reset_sysc_base_addr + k_ra8_reset_off_rstsar)));
}

pub inline fn ra8_reset_aircr() *volatile u32 {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_reset_scb_aircr_addr)));
}

pub inline fn ra8_reset_prcr() *volatile u16 {
    return @ptrFromInt(@as(usize, (k_ra8_reset_sysc_base_addr + k_ra8_reset_off_prcr)));
}

pub inline fn ra8_reset_syrstmsk0() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_reset_sysc_base_addr + k_ra8_reset_off_syrstmsk0)));
}

pub inline fn ra8_reset_syrstmsk1() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_reset_sysc_base_addr + k_ra8_reset_off_syrstmsk1)));
}

pub inline fn ra8_reset_syrstmsk2() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_reset_sysc_base_addr + k_ra8_reset_off_syrstmsk2)));
}

pub inline fn ra8_reset_temprcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_reset_sysc_base_addr + k_ra8_reset_off_temprcr)));
}

pub inline fn ra8_reset_temprlr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_reset_sysc_base_addr + k_ra8_reset_off_temprlr)));
}
