//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Zig RA8 `vreg` peripheral register definitions and MMIO accessors.

pub const Ra8VregAddr = usize;
pub const ra8_vreg_sysc_base_addr: Ra8VregAddr = 0x4001E000;
pub const ra8_vreg_sysc_ns_base_addr: Ra8VregAddr = 0x5001E000;

pub const Ra8VregOff = usize;
/// Legacy RA8M1/D1 DCDCCTL/VCCSEL offsets (absent on RA8D2/RA8P1 silicon, where
/// OFS2.DCDCEN selects DCDC vs Ext VDD; only LVOCR at 0xAB0 exists under PRCR.PRC1).
pub const ra8_vreg_off_dcdcctl: Ra8VregOff = 0x440;
pub const ra8_vreg_off_vccsel: Ra8VregOff = 0x441;
pub const ra8_vreg_off_lvocr: Ra8VregOff = 0xAB0;

pub const Ra8VregDcdcctlBit = u8;
pub const ra8_vreg_bit_dcdcon: Ra8VregDcdcctlBit = 0;
pub const ra8_vreg_bit_ocpen: Ra8VregDcdcctlBit = 1;
pub const ra8_vreg_bit_stopza: Ra8VregDcdcctlBit = 4;
pub const ra8_vreg_bit_lcboost: Ra8VregDcdcctlBit = 5;
pub const ra8_vreg_bit_fst: Ra8VregDcdcctlBit = 6;
pub const ra8_vreg_bit_pd: Ra8VregDcdcctlBit = 7;

pub const Ra8VregDcdcctlMask = u8;
pub const ra8_vreg_mask_dcdcon: Ra8VregDcdcctlMask = 0x01;
pub const ra8_vreg_mask_ocpen: Ra8VregDcdcctlMask = 0x02;
pub const ra8_vreg_mask_stopza: Ra8VregDcdcctlMask = 0x10;
pub const ra8_vreg_mask_lcboost: Ra8VregDcdcctlMask = 0x20;
pub const ra8_vreg_mask_fst: Ra8VregDcdcctlMask = 0x40;
pub const ra8_vreg_mask_pd: Ra8VregDcdcctlMask = 0x80;
pub const ra8_vreg_mask_dcdcctl_all: Ra8VregDcdcctlMask = 0xF3;

pub const Ra8VregDcdcctlStep = u8;
pub const ra8_vreg_dcdc_step_lp_vref: Ra8VregDcdcctlStep = 0x10;
pub const ra8_vreg_dcdc_step_dcdc_on: Ra8VregDcdcctlStep = 0x11;
pub const ra8_vreg_dcdc_step_with_ocp: Ra8VregDcdcctlStep = 0x13;
pub const ra8_vreg_dcdc_step_fast_on: Ra8VregDcdcctlStep = 0x53;

pub const Ra8VregVccsel = u8;
pub const ra8_vreg_vccsel_2v4_to_2v7: Ra8VregVccsel = 0;
pub const ra8_vreg_vccsel_2v7_to_3v0: Ra8VregVccsel = 1;
pub const ra8_vreg_vccsel_3v0_to_3v6: Ra8VregVccsel = 2;
pub const ra8_vreg_vccsel_mask: Ra8VregVccsel = 3;

pub const Ra8VregLvocrMask = u8;
pub const ra8_vreg_mask_lvo0e: Ra8VregLvocrMask = 0x01;
pub const ra8_vreg_mask_lvo1e: Ra8VregLvocrMask = 0x02;
pub const ra8_vreg_mask_lvo_all: Ra8VregLvocrMask = 0x03;

pub const Ra8VregTimingUs = u16;
pub const ra8_vreg_delay_iobuf_us: Ra8VregTimingUs = 10;
pub const ra8_vreg_delay_vref_us: Ra8VregTimingUs = 10;
pub const ra8_vreg_delay_dcdc_us: Ra8VregTimingUs = 2;
pub const ra8_vreg_delay_ldo_us: Ra8VregTimingUs = 60;
pub const ra8_vreg_delay_fast_us: Ra8VregTimingUs = 22;

pub inline fn ra8_vreg_dcdcctl() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_vreg_sysc_base_addr + ra8_vreg_off_dcdcctl)));
}

pub inline fn ra8_vreg_vccsel() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_vreg_sysc_base_addr + ra8_vreg_off_vccsel)));
}

pub inline fn ra8_vreg_lvocr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_vreg_sysc_base_addr + ra8_vreg_off_lvocr)));
}
