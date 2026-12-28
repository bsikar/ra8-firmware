//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `bkup` peripheral register definitions and MMIO accessors.

pub const Ra8BkupAddr = usize;
pub const k_ra8_bkup_base_addr: Ra8BkupAddr = 0x4001E000;

pub const Ra8BkupOff = u16;
pub const k_ra8_bkup_off_vbrsabar: Ra8BkupOff = 0x3B0;
pub const k_ra8_bkup_off_vbrpabars: Ra8BkupOff = 0x3B4;
pub const k_ra8_bkup_off_vbrpabarns: Ra8BkupOff = 0x3B8;
pub const k_ra8_bkup_off_bbfsar: Ra8BkupOff = 0x3D0;
pub const k_ra8_bkup_off_vbattmnselr: Ra8BkupOff = 0xA84;
pub const k_ra8_bkup_off_vbtbpcr1: Ra8BkupOff = 0xA88;
pub const k_ra8_bkup_off_vbtber: Ra8BkupOff = 0xC40;
pub const k_ra8_bkup_off_vbtbpcr2: Ra8BkupOff = 0xC45;
pub const k_ra8_bkup_off_vbtbpsr: Ra8BkupOff = 0xC46;
pub const k_ra8_bkup_off_vbtadsr: Ra8BkupOff = 0xC48;
pub const k_ra8_bkup_off_vbtadcr1: Ra8BkupOff = 0xC49;
pub const k_ra8_bkup_off_vbtadcr2: Ra8BkupOff = 0xC4A;
pub const k_ra8_bkup_off_vbtictlr: Ra8BkupOff = 0xC4C;
pub const k_ra8_bkup_off_vbtictlr2: Ra8BkupOff = 0xC4D;
pub const k_ra8_bkup_off_vbtimonr: Ra8BkupOff = 0xC4E;
pub const k_ra8_bkup_off_vbtncwcr: Ra8BkupOff = 0xC50;
pub const k_ra8_bkup_off_vbtadcr3: Ra8BkupOff = 0xC54;
pub const k_ra8_bkup_off_vbtbkr0: Ra8BkupOff = 0xD00;

pub const Ra8BkupLimits = u16;
pub const k_ra8_bkup_reg_count: Ra8BkupLimits = 128;
pub const k_ra8_bkup_reg_stride: Ra8BkupLimits = 1;
pub const k_ra8_bkup_word_count: Ra8BkupLimits = 32;
pub const k_ra8_bkup_word_stride: Ra8BkupLimits = 4;
pub const k_ra8_bkup_chan_count: Ra8BkupLimits = 3;
pub const k_ra8_bkup_saba_align: Ra8BkupLimits = 32;
pub const k_ra8_bkup_saba_align_mask: Ra8BkupLimits = 0x1F;
pub const k_ra8_bkup_saba_max: Ra8BkupLimits = 0xFFE0;

pub const Ra8BkupVbtberBit = u8;
pub const k_ra8_bkup_vbtber_bit_vbae: Ra8BkupVbtberBit = 3;

pub const Ra8BkupVbtberMask = u8;
pub const k_ra8_bkup_vbtber_mask_vbae: Ra8BkupVbtberMask = 0x08;

pub const Ra8BkupVbtbpcr1Bit = u8;
pub const k_ra8_bkup_vbtbpcr1_bit_bpwswstp: Ra8BkupVbtbpcr1Bit = 0;

pub const Ra8BkupVbtbpcr1Mask = u8;
pub const k_ra8_bkup_vbtbpcr1_mask_bpwswstp: Ra8BkupVbtbpcr1Mask = 0x01;

pub const Ra8BkupVbtbpcr2Bit = u8;
pub const k_ra8_bkup_vbtbpcr2_bit_vdete: Ra8BkupVbtbpcr2Bit = 4;
pub const k_ra8_bkup_vbtbpcr2_shift_lvl: Ra8BkupVbtbpcr2Bit = 0;

pub const Ra8BkupVbtbpcr2Mask = u8;
pub const k_ra8_bkup_vbtbpcr2_mask_vdete: Ra8BkupVbtbpcr2Mask = 0x10;
pub const k_ra8_bkup_vbtbpcr2_mask_lvl: Ra8BkupVbtbpcr2Mask = 0x07;

pub const Ra8BkupVbtbpsrBit = u8;
pub const k_ra8_bkup_vbtbpsr_bit_vbporf: Ra8BkupVbtbpsrBit = 0;
pub const k_ra8_bkup_vbtbpsr_bit_vbporm: Ra8BkupVbtbpsrBit = 4;
pub const k_ra8_bkup_vbtbpsr_bit_swm: Ra8BkupVbtbpsrBit = 5;

pub const Ra8BkupVbtbpsrMask = u8;
pub const k_ra8_bkup_vbtbpsr_mask_vbporf: Ra8BkupVbtbpsrMask = 0x01;
pub const k_ra8_bkup_vbtbpsr_mask_vbporm: Ra8BkupVbtbpsrMask = 0x10;
pub const k_ra8_bkup_vbtbpsr_mask_swm: Ra8BkupVbtbpsrMask = 0x20;

pub const Ra8BkupVbattmnselrMask = u8;
pub const k_ra8_bkup_vbattmnselr_mask_vbtmnsel: Ra8BkupVbattmnselrMask = 0x01;

pub const Ra8BkupVbtadsrMask = u8;
pub const k_ra8_bkup_vbtadsr_mask_vbtadf0: Ra8BkupVbtadsrMask = 0x01;
pub const k_ra8_bkup_vbtadsr_mask_vbtadf1: Ra8BkupVbtadsrMask = 0x02;
pub const k_ra8_bkup_vbtadsr_mask_vbtadf2: Ra8BkupVbtadsrMask = 0x04;
pub const k_ra8_bkup_vbtadsr_mask_all: Ra8BkupVbtadsrMask = 0x07;

pub const Ra8BkupVbtadcr1Mask = u8;
pub const k_ra8_bkup_vbtadcr1_mask_vbtadie0: Ra8BkupVbtadcr1Mask = 0x01;
pub const k_ra8_bkup_vbtadcr1_mask_vbtadie1: Ra8BkupVbtadcr1Mask = 0x02;
pub const k_ra8_bkup_vbtadcr1_mask_vbtadie2: Ra8BkupVbtadcr1Mask = 0x04;
pub const k_ra8_bkup_vbtadcr1_mask_vbtadce0: Ra8BkupVbtadcr1Mask = 0x10;
pub const k_ra8_bkup_vbtadcr1_mask_vbtadce1: Ra8BkupVbtadcr1Mask = 0x20;
pub const k_ra8_bkup_vbtadcr1_mask_vbtadce2: Ra8BkupVbtadcr1Mask = 0x40;
pub const k_ra8_bkup_vbtadcr1_mask_ie_all: Ra8BkupVbtadcr1Mask = 0x07;
pub const k_ra8_bkup_vbtadcr1_mask_ce_all: Ra8BkupVbtadcr1Mask = 0x70;

pub const Ra8BkupVbtadcr2Mask = u8;
pub const k_ra8_bkup_vbtadcr2_mask_vbrtces0: Ra8BkupVbtadcr2Mask = 0x01;
pub const k_ra8_bkup_vbtadcr2_mask_vbrtces1: Ra8BkupVbtadcr2Mask = 0x02;
pub const k_ra8_bkup_vbtadcr2_mask_vbrtces2: Ra8BkupVbtadcr2Mask = 0x04;
pub const k_ra8_bkup_vbtadcr2_mask_all: Ra8BkupVbtadcr2Mask = 0x07;

pub const Ra8BkupVbtadcr3Mask = u8;
pub const k_ra8_bkup_vbtadcr3_mask_vbtadze0: Ra8BkupVbtadcr3Mask = 0x01;
pub const k_ra8_bkup_vbtadcr3_mask_vbtadze1: Ra8BkupVbtadcr3Mask = 0x02;
pub const k_ra8_bkup_vbtadcr3_mask_vbtadze2: Ra8BkupVbtadcr3Mask = 0x04;
pub const k_ra8_bkup_vbtadcr3_mask_all: Ra8BkupVbtadcr3Mask = 0x07;

pub const Ra8BkupVbtictlrMask = u8;
pub const k_ra8_bkup_vbtictlr_mask_vch0inen: Ra8BkupVbtictlrMask = 0x01;
pub const k_ra8_bkup_vbtictlr_mask_vch1inen: Ra8BkupVbtictlrMask = 0x02;
pub const k_ra8_bkup_vbtictlr_mask_vch2inen: Ra8BkupVbtictlrMask = 0x04;
pub const k_ra8_bkup_vbtictlr_mask_all: Ra8BkupVbtictlrMask = 0x07;

pub const Ra8BkupVbtictlr2Mask = u8;
pub const k_ra8_bkup_vbtictlr2_mask_vch0nce: Ra8BkupVbtictlr2Mask = 0x01;
pub const k_ra8_bkup_vbtictlr2_mask_vch1nce: Ra8BkupVbtictlr2Mask = 0x02;
pub const k_ra8_bkup_vbtictlr2_mask_vch2nce: Ra8BkupVbtictlr2Mask = 0x04;
pub const k_ra8_bkup_vbtictlr2_mask_vch0eg: Ra8BkupVbtictlr2Mask = 0x10;
pub const k_ra8_bkup_vbtictlr2_mask_vch1eg: Ra8BkupVbtictlr2Mask = 0x20;
pub const k_ra8_bkup_vbtictlr2_mask_vch2eg: Ra8BkupVbtictlr2Mask = 0x40;
pub const k_ra8_bkup_vbtictlr2_mask_nce_all: Ra8BkupVbtictlr2Mask = 0x07;
pub const k_ra8_bkup_vbtictlr2_mask_eg_all: Ra8BkupVbtictlr2Mask = 0x70;

pub const Ra8BkupVbtimonrMask = u8;
pub const k_ra8_bkup_vbtimonr_mask_vch0mon: Ra8BkupVbtimonrMask = 0x01;
pub const k_ra8_bkup_vbtimonr_mask_vch1mon: Ra8BkupVbtimonrMask = 0x02;
pub const k_ra8_bkup_vbtimonr_mask_vch2mon: Ra8BkupVbtimonrMask = 0x04;
pub const k_ra8_bkup_vbtimonr_mask_all: Ra8BkupVbtimonrMask = 0x07;

pub const Ra8BkupVbtncwcrMask = u8;
pub const k_ra8_bkup_vbtncwcr_mask_vincw: Ra8BkupVbtncwcrMask = 0x07;

pub const Ra8BkupBbfsarMask = u32;
pub const k_ra8_bkup_bbfsar_mask_nonsec0: Ra8BkupBbfsarMask = 0x01;
pub const k_ra8_bkup_bbfsar_mask_nonsec1: Ra8BkupBbfsarMask = 0x02;
pub const k_ra8_bkup_bbfsar_mask_nonsec2: Ra8BkupBbfsarMask = 0x04;
pub const k_ra8_bkup_bbfsar_mask_nonsec3: Ra8BkupBbfsarMask = 0x08;
pub const k_ra8_bkup_bbfsar_mask_nonsec4: Ra8BkupBbfsarMask = 0x10;
pub const k_ra8_bkup_bbfsar_mask_nonsec5: Ra8BkupBbfsarMask = 0x20;
pub const k_ra8_bkup_bbfsar_mask_nonsec6: Ra8BkupBbfsarMask = 0x40;
pub const k_ra8_bkup_bbfsar_mask_all: Ra8BkupBbfsarMask = 0x7F;

pub inline fn ra8_bkup_vbattmnselr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_bkup_base_addr + k_ra8_bkup_off_vbattmnselr)));
}

pub inline fn ra8_bkup_vbtbpcr1() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_bkup_base_addr + k_ra8_bkup_off_vbtbpcr1)));
}

pub inline fn ra8_bkup_vbtber() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_bkup_base_addr + k_ra8_bkup_off_vbtber)));
}

pub inline fn ra8_bkup_vbtbpcr2() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_bkup_base_addr + k_ra8_bkup_off_vbtbpcr2)));
}

pub inline fn ra8_bkup_vbtbpsr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_bkup_base_addr + k_ra8_bkup_off_vbtbpsr)));
}

pub inline fn ra8_bkup_vbtadsr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_bkup_base_addr + k_ra8_bkup_off_vbtadsr)));
}

pub inline fn ra8_bkup_vbtadcr1() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_bkup_base_addr + k_ra8_bkup_off_vbtadcr1)));
}

pub inline fn ra8_bkup_vbtadcr2() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_bkup_base_addr + k_ra8_bkup_off_vbtadcr2)));
}

pub inline fn ra8_bkup_vbtadcr3() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_bkup_base_addr + k_ra8_bkup_off_vbtadcr3)));
}

pub inline fn ra8_bkup_vbtictlr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_bkup_base_addr + k_ra8_bkup_off_vbtictlr)));
}

pub inline fn ra8_bkup_vbtictlr2() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_bkup_base_addr + k_ra8_bkup_off_vbtictlr2)));
}

pub inline fn ra8_bkup_vbtimonr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_bkup_base_addr + k_ra8_bkup_off_vbtimonr)));
}

pub inline fn ra8_bkup_vbtncwcr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_bkup_base_addr + k_ra8_bkup_off_vbtncwcr)));
}

pub inline fn ra8_bkup_bbfsar() *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_bkup_base_addr + k_ra8_bkup_off_bbfsar)));
}

pub inline fn ra8_bkup_vbrsabar() *volatile u16 {
    return @ptrFromInt(@as(usize, (k_ra8_bkup_base_addr + k_ra8_bkup_off_vbrsabar)));
}

pub inline fn ra8_bkup_vbrpabars() *volatile u16 {
    return @ptrFromInt(@as(usize, (k_ra8_bkup_base_addr + k_ra8_bkup_off_vbrpabars)));
}

pub inline fn ra8_bkup_vbrpabarns() *volatile u16 {
    return @ptrFromInt(@as(usize, (k_ra8_bkup_base_addr + k_ra8_bkup_off_vbrpabarns)));
}

pub inline fn ra8_bkup_vbtbkr(index: u16) ?*volatile u8 {
    if (@as(u32, @intCast(index)) >= @as(u32, @intCast(k_ra8_bkup_reg_count))) return null;
    return @ptrFromInt((@as(usize, k_ra8_bkup_base_addr + k_ra8_bkup_off_vbtbkr0 + (index) * @as(usize, @intCast(k_ra8_bkup_reg_stride)))));
}

pub inline fn ra8_bkup_vbtbkr_word(word_index: u8) ?*volatile u32 {
    if (@as(u32, @intCast(@as(u16, word_index))) >= @as(u32, @intCast(k_ra8_bkup_word_count))) return null;
    return @ptrFromInt((@as(usize, k_ra8_bkup_base_addr + k_ra8_bkup_off_vbtbkr0 + (word_index) * @as(usize, @intCast(k_ra8_bkup_word_stride)))));
}
