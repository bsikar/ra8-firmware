//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `reset` peripheral register definitions and MMIO accessors.

pub const ra8_reset_addr_t = usize;
pub const k_ra8_reset_sysc_base_addr: ra8_reset_addr_t = 0x4001E000;
pub const k_ra8_reset_scb_aircr_addr: ra8_reset_addr_t = 0xE000ED0C;

pub const ra8_reset_offset_t = u16;
pub const k_ra8_reset_off_rstsr1: ra8_reset_offset_t = 0x0C0;
pub const k_ra8_reset_off_prcr: ra8_reset_offset_t = 0x3FA;
pub const k_ra8_reset_off_rstsar: ra8_reset_offset_t = 0x3C4;
pub const k_ra8_reset_off_rstsr0: ra8_reset_offset_t = 0xA40;
pub const k_ra8_reset_off_rstsr2: ra8_reset_offset_t = 0xA44;
pub const k_ra8_reset_off_rstsr3: ra8_reset_offset_t = 0xA48;
pub const k_ra8_reset_off_syrstmsk0: ra8_reset_offset_t = 0xAD0;
pub const k_ra8_reset_off_syrstmsk1: ra8_reset_offset_t = 0xAD4;
pub const k_ra8_reset_off_syrstmsk2: ra8_reset_offset_t = 0xAD8;
pub const k_ra8_reset_off_temprcr: ra8_reset_offset_t = 0xADC;
pub const k_ra8_reset_off_temprlr: ra8_reset_offset_t = 0xAE0;

pub const ra8_reset_prcr_bits_t = u16;
pub const k_ra8_reset_prcr_key: ra8_reset_prcr_bits_t = 0xA500;
pub const k_ra8_reset_prcr_prc5_msk: ra8_reset_prcr_bits_t = 0x0020;
pub const k_ra8_reset_prcr_pr_bits_msk: ra8_reset_prcr_bits_t = 0x00FF;

pub const ra8_reset_syrstmsk0_bits_t = u8;
pub const k_ra8_reset_syrstmsk0_iwdt_msk: ra8_reset_syrstmsk0_bits_t = 0x01;
pub const k_ra8_reset_syrstmsk0_wdt0_msk: ra8_reset_syrstmsk0_bits_t = 0x02;
pub const k_ra8_reset_syrstmsk0_sw_msk: ra8_reset_syrstmsk0_bits_t = 0x04;
pub const k_ra8_reset_syrstmsk0_clu0_msk: ra8_reset_syrstmsk0_bits_t = 0x10;
pub const k_ra8_reset_syrstmsk0_lm0_msk: ra8_reset_syrstmsk0_bits_t = 0x20;
pub const k_ra8_reset_syrstmsk0_cm_msk: ra8_reset_syrstmsk0_bits_t = 0x40;
pub const k_ra8_reset_syrstmsk0_bus_msk: ra8_reset_syrstmsk0_bits_t = 0x80;

pub const ra8_reset_syrstmsk1_bits_t = u8;
pub const k_ra8_reset_syrstmsk1_wdt1_msk: ra8_reset_syrstmsk1_bits_t = 0x02;
pub const k_ra8_reset_syrstmsk1_clu1_msk: ra8_reset_syrstmsk1_bits_t = 0x10;
pub const k_ra8_reset_syrstmsk1_lm1_msk: ra8_reset_syrstmsk1_bits_t = 0x20;

pub const ra8_reset_syrstmsk2_bits_t = u8;
pub const k_ra8_reset_syrstmsk2_pvd1_msk: ra8_reset_syrstmsk2_bits_t = 0x01;
pub const k_ra8_reset_syrstmsk2_pvd2_msk: ra8_reset_syrstmsk2_bits_t = 0x02;

pub const ra8_reset_temprcr_bits_t = u8;
pub const k_ra8_reset_temprcr_tempren_msk: ra8_reset_temprcr_bits_t = 0x01;
pub const k_ra8_reset_temprcr_tsnen_msk: ra8_reset_temprcr_bits_t = 0x02;
pub const k_ra8_reset_temprcr_cmpen_msk: ra8_reset_temprcr_bits_t = 0x04;
pub const k_ra8_reset_temprcr_tsnkeep_msk: ra8_reset_temprcr_bits_t = 0x08;

pub const ra8_reset_temprlr_bits_t = u8;
pub const k_ra8_reset_temprlr_lock_msk: ra8_reset_temprlr_bits_t = 0x01;

pub const ra8_rstsr0_bits_t = u8;
pub const k_ra8_reset_rstsr0_porf_pos: ra8_rstsr0_bits_t = 0;
pub const k_ra8_reset_rstsr0_lvd0rf_pos: ra8_rstsr0_bits_t = 1;
pub const k_ra8_reset_rstsr0_lvd1rf_pos: ra8_rstsr0_bits_t = 2;
pub const k_ra8_reset_rstsr0_lvd2rf_pos: ra8_rstsr0_bits_t = 3;
pub const k_ra8_reset_rstsr0_lvd4rf_pos: ra8_rstsr0_bits_t = 5;
pub const k_ra8_reset_rstsr0_lvd5rf_pos: ra8_rstsr0_bits_t = 6;
pub const k_ra8_reset_rstsr0_dpsrstf_pos: ra8_rstsr0_bits_t = 7;
pub const k_ra8_reset_rstsr0_porf_msk: ra8_rstsr0_bits_t = 0x01;
pub const k_ra8_reset_rstsr0_lvd0rf_msk: ra8_rstsr0_bits_t = 0x02;
pub const k_ra8_reset_rstsr0_lvd1rf_msk: ra8_rstsr0_bits_t = 0x04;
pub const k_ra8_reset_rstsr0_lvd2rf_msk: ra8_rstsr0_bits_t = 0x08;
pub const k_ra8_reset_rstsr0_lvd4rf_msk: ra8_rstsr0_bits_t = 0x20;
pub const k_ra8_reset_rstsr0_lvd5rf_msk: ra8_rstsr0_bits_t = 0x40;
pub const k_ra8_reset_rstsr0_dpsrstf_msk: ra8_rstsr0_bits_t = 0x80;

pub const ra8_rstsr1_bits_t = u32;
pub const k_ra8_reset_rstsr1_iwdtrf_pos: ra8_rstsr1_bits_t = 0;
pub const k_ra8_reset_rstsr1_wdtrf_pos: ra8_rstsr1_bits_t = 1;
pub const k_ra8_reset_rstsr1_swrf_pos: ra8_rstsr1_bits_t = 2;
pub const k_ra8_reset_rstsr1_clurf_pos: ra8_rstsr1_bits_t = 4;
pub const k_ra8_reset_rstsr1_lm0rf_pos: ra8_rstsr1_bits_t = 5;
pub const k_ra8_reset_rstsr1_bussrf_pos: ra8_rstsr1_bits_t = 10;
pub const k_ra8_reset_rstsr1_cmrf_pos: ra8_rstsr1_bits_t = 14;
pub const k_ra8_reset_rstsr1_wdt1rf_pos: ra8_rstsr1_bits_t = 17;
pub const k_ra8_reset_rstsr1_clu1rf_pos: ra8_rstsr1_bits_t = 20;
pub const k_ra8_reset_rstsr1_lm1rf_pos: ra8_rstsr1_bits_t = 21;
pub const k_ra8_reset_rstsr1_nwrf_pos: ra8_rstsr1_bits_t = 22;
pub const k_ra8_reset_rstsr1_iwdtrf_msk: ra8_rstsr1_bits_t = 0x00000001;
pub const k_ra8_reset_rstsr1_wdtrf_msk: ra8_rstsr1_bits_t = 0x00000002;
pub const k_ra8_reset_rstsr1_swrf_msk: ra8_rstsr1_bits_t = 0x00000004;
pub const k_ra8_reset_rstsr1_clurf_msk: ra8_rstsr1_bits_t = 0x00000010;
pub const k_ra8_reset_rstsr1_lm0rf_msk: ra8_rstsr1_bits_t = 0x00000020;
pub const k_ra8_reset_rstsr1_bussrf_msk: ra8_rstsr1_bits_t = 0x00000400;
pub const k_ra8_reset_rstsr1_cmrf_msk: ra8_rstsr1_bits_t = 0x00004000;
pub const k_ra8_reset_rstsr1_wdt1rf_msk: ra8_rstsr1_bits_t = 0x00020000;
pub const k_ra8_reset_rstsr1_clu1rf_msk: ra8_rstsr1_bits_t = 0x00100000;
pub const k_ra8_reset_rstsr1_lm1rf_msk: ra8_rstsr1_bits_t = 0x00200000;
pub const k_ra8_reset_rstsr1_nwrf_msk: ra8_rstsr1_bits_t = 0x00400000;

pub const ra8_rstsr2_bits_t = u8;
pub const k_ra8_reset_rstsr2_cwsf_pos: ra8_rstsr2_bits_t = 0;
pub const k_ra8_reset_rstsr2_cwsf_msk: ra8_rstsr2_bits_t = 0x01;

pub const ra8_rstsr3_bits_t = u8;
pub const k_ra8_reset_rstsr3_cvmrf_pos: ra8_rstsr3_bits_t = 0;
pub const k_ra8_reset_rstsr3_ocprf_pos: ra8_rstsr3_bits_t = 4;
pub const k_ra8_reset_rstsr3_temprf_pos: ra8_rstsr3_bits_t = 7;
pub const k_ra8_reset_rstsr3_cvmrf_msk: ra8_rstsr3_bits_t = 0x01;
pub const k_ra8_reset_rstsr3_ocprf_msk: ra8_rstsr3_bits_t = 0x10;
pub const k_ra8_reset_rstsr3_temprf_msk: ra8_rstsr3_bits_t = 0x80;

pub const ra8_rstsar_bits_t = u32;
pub const k_ra8_reset_rstsar_nonsec0_pos: ra8_rstsar_bits_t = 0;
pub const k_ra8_reset_rstsar_nonsec1_pos: ra8_rstsar_bits_t = 1;
pub const k_ra8_reset_rstsar_nonsec2_pos: ra8_rstsar_bits_t = 2;
pub const k_ra8_reset_rstsar_nonsec3_pos: ra8_rstsar_bits_t = 3;
pub const k_ra8_reset_rstsar_nonsec4_pos: ra8_rstsar_bits_t = 4;
pub const k_ra8_reset_rstsar_field_msk: ra8_rstsar_bits_t = 0x0000001F;

pub const ra8_reset_aircr_t = u32;
pub const k_ra8_reset_aircr_vectkey_pos: ra8_reset_aircr_t = 16;
pub const k_ra8_reset_aircr_vectkey_value: ra8_reset_aircr_t = 0x05FA;
pub const k_ra8_reset_aircr_sysresetreq_pos: ra8_reset_aircr_t = 2;
pub const k_ra8_reset_aircr_sysresetreq_msk: ra8_reset_aircr_t = 0x00000004;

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
