//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Zig RA8 `system` peripheral register definitions and MMIO accessors.

const common = @import("common.zig");

pub const Ra8SystemAddr = usize;
pub const ra8_system_base_addr: Ra8SystemAddr = 0x4001E000;
pub const ra8_system_ns_base_addr: Ra8SystemAddr = 0x5001E000;

pub const Ra8SystemOffset = u16;
pub const ra8_sys_off_vscr: Ra8SystemOffset = 0x014;
pub const ra8_sys_off_sckdivcr: Ra8SystemOffset = 0x020;
pub const ra8_sys_off_sckdivcr2: Ra8SystemOffset = 0x024;
pub const ra8_sys_off_sckscr: Ra8SystemOffset = 0x026;
pub const ra8_sys_off_pllcr: Ra8SystemOffset = 0x02A;
pub const ra8_sys_off_moscr: Ra8SystemOffset = 0x032;
pub const ra8_sys_off_hococr: Ra8SystemOffset = 0x036;
pub const ra8_sys_off_oscsf: Ra8SystemOffset = 0x03C;
pub const ra8_sys_off_pll2cr: Ra8SystemOffset = 0x04A;
pub const ra8_sys_off_pllccr2: Ra8SystemOffset = 0x04C;
pub const ra8_sys_off_pll2ccr2: Ra8SystemOffset = 0x04E;
pub const ra8_sys_off_scickdivcr: Ra8SystemOffset = 0x054;
pub const ra8_sys_off_scickcr: Ra8SystemOffset = 0x055;
pub const ra8_sys_off_eswckdivcr: Ra8SystemOffset = 0x0D5;
pub const ra8_sys_off_eswpckdivcr: Ra8SystemOffset = 0x0D6;
pub const ra8_sys_off_eswckcr: Ra8SystemOffset = 0x0DB;
pub const ra8_sys_off_eswpckcr: Ra8SystemOffset = 0x0DC;
pub const ra8_sys_off_usbckdivcr: Ra8SystemOffset = 0x06C;
pub const ra8_sys_off_octackdivcr: Ra8SystemOffset = 0x06D;
pub const ra8_sys_off_canfdckdivcr: Ra8SystemOffset = 0x06E;
pub const ra8_sys_off_usb60ckdivcr: Ra8SystemOffset = 0x06F;
pub const ra8_sys_off_usbckcr: Ra8SystemOffset = 0x074;
pub const ra8_sys_off_octackcr: Ra8SystemOffset = 0x075;
pub const ra8_sys_off_canfdckcr: Ra8SystemOffset = 0x076;
pub const ra8_sys_off_usb60ckcr: Ra8SystemOffset = 0x077;
pub const ra8_sys_off_moscwtcr: Ra8SystemOffset = 0x0A2;
pub const ra8_sys_off_pdctreswm: Ra8SystemOffset = 0x118;
pub const ra8_sys_off_pllccr: Ra8SystemOffset = 0x0AC;
pub const ra8_sys_off_rstsr1: Ra8SystemOffset = 0x0C0;
pub const ra8_sys_off_pll2ccr: Ra8SystemOffset = 0x0C8;
/// RA8D2/RA8P1/RA8E1 PRCR_S offset (HUM R01UH1065EJ Ch 13.2.1); RA4T1 uses 0x3FE.
pub const ra8_sys_off_prcr: Ra8SystemOffset = 0x3FA;
pub const ra4t1_sys_off_prcr: Ra8SystemOffset = 0x3FE;
pub const ra8_sys_off_rstsr0: Ra8SystemOffset = 0xA40;
pub const ra8_sys_off_rstsr2: Ra8SystemOffset = 0xA44;
pub const ra8_sys_off_lococr: Ra8SystemOffset = 0x400;
pub const ra8_sys_off_sosccr: Ra8SystemOffset = 0xC00;
pub const ra8_sys_off_somcr: Ra8SystemOffset = 0xC01;

pub const Ra8VscrBit = u32;
pub const ra8_vscr_bit_vscm: Ra8VscrBit = (@as(u32, 1) << 0);
pub const ra8_vscr_bit_vscmtsf: Ra8VscrBit = (@as(u32, 1) << 4);

pub const Ra8MoscrBit = u8;
pub const ra8_moscr_mostp_mask: Ra8MoscrBit = (@as(u8, 1) << 0);

pub const Ra8SosccrBit = u8;
pub const ra8_sosccr_sostp_mask: Ra8SosccrBit = (@as(u8, 1) << 0);

pub const Ra8SomcrDrv = u8;
pub const ra8_somcr_drv_standard: Ra8SomcrDrv = 0x0;
pub const ra8_somcr_drv_lp1: Ra8SomcrDrv = 0x1;
pub const ra8_somcr_drv_lp2: Ra8SomcrDrv = 0x2;
pub const ra8_somcr_drv_lp3: Ra8SomcrDrv = 0x3;

pub const Ra8LococrBit = u8;
pub const ra8_lococr_lcstp_mask: Ra8LococrBit = (@as(u8, 1) << 0);

pub const Ra8OscsfBit = u8;
pub const ra8_oscsf_bit_hocosf: Ra8OscsfBit = 0;
pub const ra8_oscsf_bit_moscsf: Ra8OscsfBit = 3;
pub const ra8_oscsf_bit_pll1sf: Ra8OscsfBit = 5;
pub const ra8_oscsf_bit_pll2sf: Ra8OscsfBit = 6;

pub const Ra8Prcr = u16;
pub const ra8_prcr_key: Ra8Prcr = 0xA500;
pub const ra8_prcr_grp0_cgc: Ra8Prcr = 0x0001;
pub const ra8_prcr_grp1_lpm: Ra8Prcr = 0x0002;
pub const ra8_prcr_grp3_pvd: Ra8Prcr = 0x0008;
pub const ra8_prcr_grp4_sar: Ra8Prcr = 0x0010;
pub const ra8_prcr_grp5_rst: Ra8Prcr = 0x0020;
pub const ra8_prcr_unlock_cgc: Ra8Prcr = (ra8_prcr_key | ra8_prcr_grp0_cgc);
pub const ra8_prcr_unlock_lpm: Ra8Prcr = (ra8_prcr_key | ra8_prcr_grp1_lpm);
pub const ra8_prcr_unlock_pvd: Ra8Prcr = (ra8_prcr_key | ra8_prcr_grp3_pvd);
pub const ra8_prcr_unlock_sar: Ra8Prcr = (ra8_prcr_key | ra8_prcr_grp4_sar);
pub const ra8_prcr_unlock_rst: Ra8Prcr = (ra8_prcr_key | ra8_prcr_grp5_rst);
pub const ra8_prcr_lock_all: Ra8Prcr = ra8_prcr_key;

pub const Ra8Rstsr0Bit = u8;
pub const ra8_rstsr0_bit_porf: Ra8Rstsr0Bit = 0;
pub const ra8_rstsr0_bit_lvd0: Ra8Rstsr0Bit = 1;
pub const ra8_rstsr0_bit_lvd1: Ra8Rstsr0Bit = 2;
pub const ra8_rstsr0_bit_lvd2: Ra8Rstsr0Bit = 3;

pub const Ra8Rstsr2Bit = u8;
pub const ra8_rstsr2_bit_cwsf: Ra8Rstsr2Bit = 0;
pub const ra8_rstsr2_bit_iwdtrf: Ra8Rstsr2Bit = 1;
pub const ra8_rstsr2_bit_wdtrf: Ra8Rstsr2Bit = 2;
pub const ra8_rstsr2_bit_swrf: Ra8Rstsr2Bit = 3;

pub inline fn ra8_sys_vscr() *volatile u32 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_vscr)));
}

pub inline fn ra8_sys_sckdivcr() *volatile u32 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_sckdivcr)));
}

pub inline fn ra8_sys_scickdivcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_scickdivcr)));
}

pub inline fn ra8_sys_scickcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_scickcr)));
}

pub inline fn ra8_sys_sckscr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_sckscr)));
}

pub inline fn ra8_sys_hococr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_hococr)));
}

pub inline fn ra8_sys_sosccr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_sosccr)));
}

pub inline fn ra8_sys_somcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_somcr)));
}

pub inline fn ra8_sys_lococr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_lococr)));
}

pub inline fn ra8_sys_moscwtcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_moscwtcr)));
}

pub inline fn ra8_sys_pllccr() *volatile u32 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_pllccr)));
}

pub inline fn ra8_sys_pllccr2() *volatile u16 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_pllccr2)));
}

pub inline fn ra8_sys_pll2ccr() *volatile u32 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_pll2ccr)));
}

pub inline fn ra8_sys_pll2cr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_pll2cr)));
}

pub inline fn ra8_sys_pll2ccr2() *volatile u16 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_pll2ccr2)));
}

pub inline fn ra8_sys_oscsf() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_oscsf)));
}

pub inline fn ra8_sys_pllcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_pllcr)));
}

pub inline fn ra8_sys_sckdivcr2() *volatile u16 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_sckdivcr2)));
}

pub inline fn ra8_sys_rstsr1() *volatile u32 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_rstsr1)));
}

pub inline fn ra8_sys_prcr() *volatile u16 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_prcr)));
}

pub inline fn ra8_sys_rstsr0() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_rstsr0)));
}

pub inline fn ra8_sys_rstsr2() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_rstsr2)));
}

pub const Ra8UsbckcrBit = u8;
pub const ra8_usbckcr_shift_sel: Ra8UsbckcrBit = 0;
pub const ra8_usbckcr_mask_sel: Ra8UsbckcrBit = 0x0F;
pub const ra8_usbckcr_bit_sreq: Ra8UsbckcrBit = 6;
pub const ra8_usbckcr_bit_srdy: Ra8UsbckcrBit = 7;

pub const Ra8Usbcksel = u8;
pub const ra8_usbcksel_hoco: Ra8Usbcksel = 0;
pub const ra8_usbcksel_main: Ra8Usbcksel = 3;
pub const ra8_usbcksel_pll1p: Ra8Usbcksel = 5;
pub const ra8_usbcksel_pll2p: Ra8Usbcksel = 6;
pub const ra8_usbcksel_pll1q: Ra8Usbcksel = 7;
pub const ra8_usbcksel_pll1r: Ra8Usbcksel = 8;
pub const ra8_usbcksel_pll2q: Ra8Usbcksel = 9;
pub const ra8_usbcksel_pll2r: Ra8Usbcksel = 10;

pub inline fn ra8_sys_usbckdivcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_usbckdivcr)));
}

pub inline fn ra8_sys_usbckcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_usbckcr)));
}

pub inline fn ra8_sys_usb60ckcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_usb60ckcr)));
}

pub inline fn ra8_sys_usb60ckdivcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_usb60ckdivcr)));
}

pub inline fn ra8_sys_canfdckcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_canfdckcr)));
}

pub inline fn ra8_sys_canfdckdivcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_canfdckdivcr)));
}

pub inline fn ra8_sys_octackcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_octackcr)));
}

pub inline fn ra8_sys_octackdivcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_octackdivcr)));
}

pub const Ra8Eswcksel = u8;
pub const ra8_eswcksel_hoco: Ra8Eswcksel = 0;
pub const ra8_eswcksel_moco: Ra8Eswcksel = 1;
pub const ra8_eswcksel_loco: Ra8Eswcksel = 2;
pub const ra8_eswcksel_main: Ra8Eswcksel = 3;
pub const ra8_eswcksel_pll1p: Ra8Eswcksel = 5;
pub const ra8_eswcksel_pll2p: Ra8Eswcksel = 6;
pub const ra8_eswcksel_pll1q: Ra8Eswcksel = 7;
pub const ra8_eswcksel_pll1r: Ra8Eswcksel = 8;
pub const ra8_eswcksel_pll2q: Ra8Eswcksel = 9;
pub const ra8_eswcksel_pll2r: Ra8Eswcksel = 10;

pub const Ra8EswckcrBit = u8;
pub const ra8_eswckcr_shift_sel: Ra8EswckcrBit = 0;
pub const ra8_eswckcr_mask_sel: Ra8EswckcrBit = 0x0F;
pub const ra8_eswckcr_bit_sreq: Ra8EswckcrBit = 6;
pub const ra8_eswckcr_bit_srdy: Ra8EswckcrBit = 7;

pub inline fn ra8_sys_eswckcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_eswckcr)));
}

pub inline fn ra8_sys_eswckdivcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_eswckdivcr)));
}

pub inline fn ra8_sys_eswpckcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_eswpckcr)));
}

pub inline fn ra8_sys_eswpckdivcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_eswpckdivcr)));
}

pub const Ra8PdctreswmBit = u8;
pub const ra8_pdctr_bit_pdde: Ra8PdctreswmBit = 0;
pub const ra8_pdctr_bit_pdcsf: Ra8PdctreswmBit = 6;
pub const ra8_pdctr_bit_pdpgsf: Ra8PdctreswmBit = 7;

pub inline fn ra8_sys_pdctreswm() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_system_base_addr + ra8_sys_off_pdctreswm)));
}

pub inline fn ra8_sys_prcr_unlock_cgc() void {
    ra8_sys_prcr().* = ra8_prcr_unlock_cgc;
}

pub inline fn ra8_sys_prcr_lock_all() void {
    ra8_sys_prcr().* = ra8_prcr_lock_all;
}

/// Device-aware PRCR offset (0x3FA on RA8D2/RA8P1/RA8E1; 0x3FE on RA4T1).
pub inline fn ra8_sys_prcr_off_for(dev: common.Ra8Device) Ra8SystemOffset {
    return switch (dev) {
        .ra8d2, .ra8p1, .ra8e1 => ra8_sys_off_prcr,
        .ra4t1 => ra4t1_sys_off_prcr,
    };
}

/// Device-aware PRCR pointer (prevents 0x3FA misuse on RA4T1).
pub inline fn ra8_sys_prcr_for(comptime dev: common.Ra8Device) *volatile u16 {
    return @ptrFromInt(ra8_system_base_addr + @as(usize, ra8_sys_prcr_off_for(dev)));
}
