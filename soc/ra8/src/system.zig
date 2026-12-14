//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `system` peripheral register definitions and MMIO accessors.

pub const ra8_system_addr_t = usize;
pub const k_ra8_system_base_addr: ra8_system_addr_t = 0x4001E000;

pub const ra8_system_offset_t = u16;
pub const k_ra8_sys_off_vscr: ra8_system_offset_t = 0x014;
pub const k_ra8_sys_off_sckdivcr: ra8_system_offset_t = 0x020;
pub const k_ra8_sys_off_sckdivcr2: ra8_system_offset_t = 0x024;
pub const k_ra8_sys_off_sckscr: ra8_system_offset_t = 0x026;
pub const k_ra8_sys_off_pllcr: ra8_system_offset_t = 0x02A;
pub const k_ra8_sys_off_moscr: ra8_system_offset_t = 0x032;
pub const k_ra8_sys_off_hococr: ra8_system_offset_t = 0x036;
pub const k_ra8_sys_off_oscsf: ra8_system_offset_t = 0x03C;
pub const k_ra8_sys_off_pll2cr: ra8_system_offset_t = 0x04A;
pub const k_ra8_sys_off_pllccr2: ra8_system_offset_t = 0x04C;
pub const k_ra8_sys_off_pll2ccr2: ra8_system_offset_t = 0x04E;
pub const k_ra8_sys_off_scickdivcr: ra8_system_offset_t = 0x054;
pub const k_ra8_sys_off_scickcr: ra8_system_offset_t = 0x055;
pub const k_ra8_sys_off_eswckdivcr: ra8_system_offset_t = 0x0D5;
pub const k_ra8_sys_off_eswpckdivcr: ra8_system_offset_t = 0x0D6;
pub const k_ra8_sys_off_eswckcr: ra8_system_offset_t = 0x0DB;
pub const k_ra8_sys_off_eswpckcr: ra8_system_offset_t = 0x0DC;
pub const k_ra8_sys_off_usbckdivcr: ra8_system_offset_t = 0x06C;
pub const k_ra8_sys_off_octackdivcr: ra8_system_offset_t = 0x06D;
pub const k_ra8_sys_off_canfdckdivcr: ra8_system_offset_t = 0x06E;
pub const k_ra8_sys_off_usb60ckdivcr: ra8_system_offset_t = 0x06F;
pub const k_ra8_sys_off_usbckcr: ra8_system_offset_t = 0x074;
pub const k_ra8_sys_off_octackcr: ra8_system_offset_t = 0x075;
pub const k_ra8_sys_off_canfdckcr: ra8_system_offset_t = 0x076;
pub const k_ra8_sys_off_usb60ckcr: ra8_system_offset_t = 0x077;
pub const k_ra8_sys_off_moscwtcr: ra8_system_offset_t = 0x0A2;
pub const k_ra8_sys_off_pdctreswm: ra8_system_offset_t = 0x118;
pub const k_ra8_sys_off_pllccr: ra8_system_offset_t = 0x0AC;
pub const k_ra8_sys_off_rstsr1: ra8_system_offset_t = 0x0C0;
pub const k_ra8_sys_off_pll2ccr: ra8_system_offset_t = 0x0C8;
pub const k_ra8_sys_off_prcr: ra8_system_offset_t = 0x3FA;
pub const k_ra8_sys_off_rstsr0: ra8_system_offset_t = 0xA40;
pub const k_ra8_sys_off_rstsr2: ra8_system_offset_t = 0xA44;
pub const k_ra8_sys_off_lococr: ra8_system_offset_t = 0x400;
pub const k_ra8_sys_off_sosccr: ra8_system_offset_t = 0xC00;
pub const k_ra8_sys_off_somcr: ra8_system_offset_t = 0xC01;

pub const ra8_vscr_bit_t = u32;
pub const k_ra8_vscr_bit_vscm: ra8_vscr_bit_t = (@as(u32, 1) << 0);
pub const k_ra8_vscr_bit_vscmtsf: ra8_vscr_bit_t = (@as(u32, 1) << 4);

pub const ra8_moscr_bit_t = u8;
pub const k_ra8_moscr_mostp_mask: ra8_moscr_bit_t = (@as(u8, 1) << 0);

pub const ra8_sosccr_bit_t = u8;
pub const k_ra8_sosccr_sostp_mask: ra8_sosccr_bit_t = (@as(u8, 1) << 0);

pub const ra8_somcr_drv_t = u8;
pub const k_ra8_somcr_drv_standard: ra8_somcr_drv_t = 0x0;
pub const k_ra8_somcr_drv_lp1: ra8_somcr_drv_t = 0x1;
pub const k_ra8_somcr_drv_lp2: ra8_somcr_drv_t = 0x2;
pub const k_ra8_somcr_drv_lp3: ra8_somcr_drv_t = 0x3;

pub const ra8_lococr_bit_t = u8;
pub const k_ra8_lococr_lcstp_mask: ra8_lococr_bit_t = (@as(u8, 1) << 0);

pub const ra8_oscsf_bit_t = u8;
pub const k_ra8_oscsf_bit_hocosf: ra8_oscsf_bit_t = 0;
pub const k_ra8_oscsf_bit_moscsf: ra8_oscsf_bit_t = 3;
pub const k_ra8_oscsf_bit_pll1sf: ra8_oscsf_bit_t = 5;
pub const k_ra8_oscsf_bit_pll2sf: ra8_oscsf_bit_t = 6;

pub const ra8_prcr_t = u16;
pub const k_ra8_prcr_key: ra8_prcr_t = 0xA500;
pub const k_ra8_prcr_grp0_cgc: ra8_prcr_t = 0x0001;
pub const k_ra8_prcr_grp1_lpm: ra8_prcr_t = 0x0002;
pub const k_ra8_prcr_grp3_pvd: ra8_prcr_t = 0x0008;
pub const k_ra8_prcr_grp4_sar: ra8_prcr_t = 0x0010;
pub const k_ra8_prcr_grp5_rst: ra8_prcr_t = 0x0020;
pub const k_ra8_prcr_unlock_cgc: ra8_prcr_t = (k_ra8_prcr_key | k_ra8_prcr_grp0_cgc);
pub const k_ra8_prcr_unlock_lpm: ra8_prcr_t = (k_ra8_prcr_key | k_ra8_prcr_grp1_lpm);
pub const k_ra8_prcr_unlock_pvd: ra8_prcr_t = (k_ra8_prcr_key | k_ra8_prcr_grp3_pvd);
pub const k_ra8_prcr_unlock_sar: ra8_prcr_t = (k_ra8_prcr_key | k_ra8_prcr_grp4_sar);
pub const k_ra8_prcr_unlock_rst: ra8_prcr_t = (k_ra8_prcr_key | k_ra8_prcr_grp5_rst);
pub const k_ra8_prcr_lock_all: ra8_prcr_t = k_ra8_prcr_key;

pub const ra8_rstsr0_bit_t = u8;
pub const k_ra8_rstsr0_bit_porf: ra8_rstsr0_bit_t = 0;
pub const k_ra8_rstsr0_bit_lvd0: ra8_rstsr0_bit_t = 1;
pub const k_ra8_rstsr0_bit_lvd1: ra8_rstsr0_bit_t = 2;
pub const k_ra8_rstsr0_bit_lvd2: ra8_rstsr0_bit_t = 3;

pub const ra8_rstsr2_bit_t = u8;
pub const k_ra8_rstsr2_bit_cwsf: ra8_rstsr2_bit_t = 0;
pub const k_ra8_rstsr2_bit_iwdtrf: ra8_rstsr2_bit_t = 1;
pub const k_ra8_rstsr2_bit_wdtrf: ra8_rstsr2_bit_t = 2;
pub const k_ra8_rstsr2_bit_swrf: ra8_rstsr2_bit_t = 3;

pub inline fn ra8_sys_vscr() *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_vscr)));
}

pub inline fn ra8_sys_sckdivcr() *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_sckdivcr)));
}

pub inline fn ra8_sys_scickdivcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_scickdivcr)));
}

pub inline fn ra8_sys_scickcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_scickcr)));
}

pub inline fn ra8_sys_sckscr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_sckscr)));
}

pub inline fn ra8_sys_hococr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_hococr)));
}

pub inline fn ra8_sys_sosccr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_sosccr)));
}

pub inline fn ra8_sys_somcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_somcr)));
}

pub inline fn ra8_sys_lococr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_lococr)));
}

pub inline fn ra8_sys_moscwtcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_moscwtcr)));
}

pub inline fn ra8_sys_pllccr() *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_pllccr)));
}

pub inline fn ra8_sys_pllccr2() *volatile u16 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_pllccr2)));
}

pub inline fn ra8_sys_pll2ccr() *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_pll2ccr)));
}

pub inline fn ra8_sys_pll2cr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_pll2cr)));
}

pub inline fn ra8_sys_pll2ccr2() *volatile u16 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_pll2ccr2)));
}

pub inline fn ra8_sys_oscsf() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_oscsf)));
}

pub inline fn ra8_sys_pllcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_pllcr)));
}

pub inline fn ra8_sys_sckdivcr2() *volatile u16 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_sckdivcr2)));
}

pub inline fn ra8_sys_rstsr1() *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_rstsr1)));
}

pub inline fn ra8_sys_prcr() *volatile u16 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_prcr)));
}

pub inline fn ra8_sys_rstsr0() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_rstsr0)));
}

pub inline fn ra8_sys_rstsr2() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_rstsr2)));
}

pub const ra8_usbckcr_bit_t = u8;
pub const k_ra8_usbckcr_shift_sel: ra8_usbckcr_bit_t = 0;
pub const k_ra8_usbckcr_mask_sel: ra8_usbckcr_bit_t = 0x0F;
pub const k_ra8_usbckcr_bit_sreq: ra8_usbckcr_bit_t = 6;
pub const k_ra8_usbckcr_bit_srdy: ra8_usbckcr_bit_t = 7;

pub const ra8_usbcksel_t = u8;
pub const k_ra8_usbcksel_hoco: ra8_usbcksel_t = 0;
pub const k_ra8_usbcksel_main: ra8_usbcksel_t = 3;
pub const k_ra8_usbcksel_pll1p: ra8_usbcksel_t = 5;
pub const k_ra8_usbcksel_pll2p: ra8_usbcksel_t = 6;
pub const k_ra8_usbcksel_pll1q: ra8_usbcksel_t = 7;
pub const k_ra8_usbcksel_pll1r: ra8_usbcksel_t = 8;
pub const k_ra8_usbcksel_pll2q: ra8_usbcksel_t = 9;
pub const k_ra8_usbcksel_pll2r: ra8_usbcksel_t = 10;

pub inline fn ra8_sys_usbckdivcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_usbckdivcr)));
}

pub inline fn ra8_sys_usbckcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_usbckcr)));
}

pub inline fn ra8_sys_usb60ckcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_usb60ckcr)));
}

pub inline fn ra8_sys_usb60ckdivcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_usb60ckdivcr)));
}

pub inline fn ra8_sys_canfdckcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_canfdckcr)));
}

pub inline fn ra8_sys_canfdckdivcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_canfdckdivcr)));
}

pub inline fn ra8_sys_octackcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_octackcr)));
}

pub inline fn ra8_sys_octackdivcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_octackdivcr)));
}

pub const ra8_eswcksel_t = u8;
pub const k_ra8_eswcksel_hoco: ra8_eswcksel_t = 0;
pub const k_ra8_eswcksel_moco: ra8_eswcksel_t = 1;
pub const k_ra8_eswcksel_loco: ra8_eswcksel_t = 2;
pub const k_ra8_eswcksel_main: ra8_eswcksel_t = 3;
pub const k_ra8_eswcksel_pll1p: ra8_eswcksel_t = 5;
pub const k_ra8_eswcksel_pll2p: ra8_eswcksel_t = 6;
pub const k_ra8_eswcksel_pll1q: ra8_eswcksel_t = 7;
pub const k_ra8_eswcksel_pll1r: ra8_eswcksel_t = 8;
pub const k_ra8_eswcksel_pll2q: ra8_eswcksel_t = 9;
pub const k_ra8_eswcksel_pll2r: ra8_eswcksel_t = 10;

pub const ra8_eswckcr_bit_t = u8;
pub const k_ra8_eswckcr_shift_sel: ra8_eswckcr_bit_t = 0;
pub const k_ra8_eswckcr_mask_sel: ra8_eswckcr_bit_t = 0x0F;
pub const k_ra8_eswckcr_bit_sreq: ra8_eswckcr_bit_t = 6;
pub const k_ra8_eswckcr_bit_srdy: ra8_eswckcr_bit_t = 7;

pub inline fn ra8_sys_eswckcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_eswckcr)));
}

pub inline fn ra8_sys_eswckdivcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_eswckdivcr)));
}

pub inline fn ra8_sys_eswpckcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_eswpckcr)));
}

pub inline fn ra8_sys_eswpckdivcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_eswpckdivcr)));
}

pub const ra8_pdctreswm_bit_t = u8;
pub const k_ra8_pdctr_bit_pdde: ra8_pdctreswm_bit_t = 0;
pub const k_ra8_pdctr_bit_pdcsf: ra8_pdctreswm_bit_t = 6;
pub const k_ra8_pdctr_bit_pdpgsf: ra8_pdctreswm_bit_t = 7;

pub inline fn ra8_sys_pdctreswm() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_system_base_addr + k_ra8_sys_off_pdctreswm)));
}

pub inline fn ra8_sys_prcr_unlock_cgc() void {
    ra8_sys_prcr().* = k_ra8_prcr_unlock_cgc;
}

pub inline fn ra8_sys_prcr_lock_all() void {
    ra8_sys_prcr().* = k_ra8_prcr_lock_all;
}
