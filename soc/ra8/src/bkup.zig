//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `bkup` peripheral register definitions and MMIO accessors.

pub const ra8_bkup_addr_t = usize;
pub const k_ra8_bkup_base_addr: ra8_bkup_addr_t = 0x4001E000;

pub const ra8_bkup_off_t = u16;
pub const k_ra8_bkup_off_vbrsabar: ra8_bkup_off_t = 0x3B0;
pub const k_ra8_bkup_off_vbrpabars: ra8_bkup_off_t = 0x3B4;
pub const k_ra8_bkup_off_vbrpabarns: ra8_bkup_off_t = 0x3B8;
pub const k_ra8_bkup_off_bbfsar: ra8_bkup_off_t = 0x3D0;
pub const k_ra8_bkup_off_vbattmnselr: ra8_bkup_off_t = 0xA84;
pub const k_ra8_bkup_off_vbtbpcr1: ra8_bkup_off_t = 0xA88;
pub const k_ra8_bkup_off_vbtber: ra8_bkup_off_t = 0xC40;
pub const k_ra8_bkup_off_vbtbpcr2: ra8_bkup_off_t = 0xC45;
pub const k_ra8_bkup_off_vbtbpsr: ra8_bkup_off_t = 0xC46;
pub const k_ra8_bkup_off_vbtadsr: ra8_bkup_off_t = 0xC48;
pub const k_ra8_bkup_off_vbtadcr1: ra8_bkup_off_t = 0xC49;
pub const k_ra8_bkup_off_vbtadcr2: ra8_bkup_off_t = 0xC4A;
pub const k_ra8_bkup_off_vbtictlr: ra8_bkup_off_t = 0xC4C;
pub const k_ra8_bkup_off_vbtictlr2: ra8_bkup_off_t = 0xC4D;
pub const k_ra8_bkup_off_vbtimonr: ra8_bkup_off_t = 0xC4E;
pub const k_ra8_bkup_off_vbtncwcr: ra8_bkup_off_t = 0xC50;
pub const k_ra8_bkup_off_vbtadcr3: ra8_bkup_off_t = 0xC54;
pub const k_ra8_bkup_off_vbtbkr0: ra8_bkup_off_t = 0xD00;

pub const ra8_bkup_limits_t = u16;
pub const k_ra8_bkup_reg_count: ra8_bkup_limits_t = 128;
pub const k_ra8_bkup_reg_stride: ra8_bkup_limits_t = 1;
pub const k_ra8_bkup_word_count: ra8_bkup_limits_t = 32;
pub const k_ra8_bkup_word_stride: ra8_bkup_limits_t = 4;
pub const k_ra8_bkup_chan_count: ra8_bkup_limits_t = 3;
pub const k_ra8_bkup_saba_align: ra8_bkup_limits_t = 32;
pub const k_ra8_bkup_saba_align_mask: ra8_bkup_limits_t = 0x1F;
pub const k_ra8_bkup_saba_max: ra8_bkup_limits_t = 0xFFE0;

pub const ra8_bkup_vbtber_bit_t = u8;
pub const k_ra8_bkup_vbtber_bit_vbae: ra8_bkup_vbtber_bit_t = 3;

pub const ra8_bkup_vbtber_mask_t = u8;
pub const k_ra8_bkup_vbtber_mask_vbae: ra8_bkup_vbtber_mask_t = 0x08;

pub const ra8_bkup_vbtbpcr1_bit_t = u8;
pub const k_ra8_bkup_vbtbpcr1_bit_bpwswstp: ra8_bkup_vbtbpcr1_bit_t = 0;

pub const ra8_bkup_vbtbpcr1_mask_t = u8;
pub const k_ra8_bkup_vbtbpcr1_mask_bpwswstp: ra8_bkup_vbtbpcr1_mask_t = 0x01;

pub const ra8_bkup_vbtbpcr2_bit_t = u8;
pub const k_ra8_bkup_vbtbpcr2_bit_vdete: ra8_bkup_vbtbpcr2_bit_t = 4;
pub const k_ra8_bkup_vbtbpcr2_shift_lvl: ra8_bkup_vbtbpcr2_bit_t = 0;

pub const ra8_bkup_vbtbpcr2_mask_t = u8;
pub const k_ra8_bkup_vbtbpcr2_mask_vdete: ra8_bkup_vbtbpcr2_mask_t = 0x10;
pub const k_ra8_bkup_vbtbpcr2_mask_lvl: ra8_bkup_vbtbpcr2_mask_t = 0x07;

pub const ra8_bkup_vbtbpsr_bit_t = u8;
pub const k_ra8_bkup_vbtbpsr_bit_vbporf: ra8_bkup_vbtbpsr_bit_t = 0;
pub const k_ra8_bkup_vbtbpsr_bit_vbporm: ra8_bkup_vbtbpsr_bit_t = 4;
pub const k_ra8_bkup_vbtbpsr_bit_swm: ra8_bkup_vbtbpsr_bit_t = 5;

pub const ra8_bkup_vbtbpsr_mask_t = u8;
pub const k_ra8_bkup_vbtbpsr_mask_vbporf: ra8_bkup_vbtbpsr_mask_t = 0x01;
pub const k_ra8_bkup_vbtbpsr_mask_vbporm: ra8_bkup_vbtbpsr_mask_t = 0x10;
pub const k_ra8_bkup_vbtbpsr_mask_swm: ra8_bkup_vbtbpsr_mask_t = 0x20;

pub const ra8_bkup_vbattmnselr_mask_t = u8;
pub const k_ra8_bkup_vbattmnselr_mask_vbtmnsel: ra8_bkup_vbattmnselr_mask_t = 0x01;

pub const ra8_bkup_vbtadsr_mask_t = u8;
pub const k_ra8_bkup_vbtadsr_mask_vbtadf0: ra8_bkup_vbtadsr_mask_t = 0x01;
pub const k_ra8_bkup_vbtadsr_mask_vbtadf1: ra8_bkup_vbtadsr_mask_t = 0x02;
pub const k_ra8_bkup_vbtadsr_mask_vbtadf2: ra8_bkup_vbtadsr_mask_t = 0x04;
pub const k_ra8_bkup_vbtadsr_mask_all: ra8_bkup_vbtadsr_mask_t = 0x07;

pub const ra8_bkup_vbtadcr1_mask_t = u8;
pub const k_ra8_bkup_vbtadcr1_mask_vbtadie0: ra8_bkup_vbtadcr1_mask_t = 0x01;
pub const k_ra8_bkup_vbtadcr1_mask_vbtadie1: ra8_bkup_vbtadcr1_mask_t = 0x02;
pub const k_ra8_bkup_vbtadcr1_mask_vbtadie2: ra8_bkup_vbtadcr1_mask_t = 0x04;
pub const k_ra8_bkup_vbtadcr1_mask_vbtadce0: ra8_bkup_vbtadcr1_mask_t = 0x10;
pub const k_ra8_bkup_vbtadcr1_mask_vbtadce1: ra8_bkup_vbtadcr1_mask_t = 0x20;
pub const k_ra8_bkup_vbtadcr1_mask_vbtadce2: ra8_bkup_vbtadcr1_mask_t = 0x40;
pub const k_ra8_bkup_vbtadcr1_mask_ie_all: ra8_bkup_vbtadcr1_mask_t = 0x07;
pub const k_ra8_bkup_vbtadcr1_mask_ce_all: ra8_bkup_vbtadcr1_mask_t = 0x70;

pub const ra8_bkup_vbtadcr2_mask_t = u8;
pub const k_ra8_bkup_vbtadcr2_mask_vbrtces0: ra8_bkup_vbtadcr2_mask_t = 0x01;
pub const k_ra8_bkup_vbtadcr2_mask_vbrtces1: ra8_bkup_vbtadcr2_mask_t = 0x02;
pub const k_ra8_bkup_vbtadcr2_mask_vbrtces2: ra8_bkup_vbtadcr2_mask_t = 0x04;
pub const k_ra8_bkup_vbtadcr2_mask_all: ra8_bkup_vbtadcr2_mask_t = 0x07;

pub const ra8_bkup_vbtadcr3_mask_t = u8;
pub const k_ra8_bkup_vbtadcr3_mask_vbtadze0: ra8_bkup_vbtadcr3_mask_t = 0x01;
pub const k_ra8_bkup_vbtadcr3_mask_vbtadze1: ra8_bkup_vbtadcr3_mask_t = 0x02;
pub const k_ra8_bkup_vbtadcr3_mask_vbtadze2: ra8_bkup_vbtadcr3_mask_t = 0x04;
pub const k_ra8_bkup_vbtadcr3_mask_all: ra8_bkup_vbtadcr3_mask_t = 0x07;

pub const ra8_bkup_vbtictlr_mask_t = u8;
pub const k_ra8_bkup_vbtictlr_mask_vch0inen: ra8_bkup_vbtictlr_mask_t = 0x01;
pub const k_ra8_bkup_vbtictlr_mask_vch1inen: ra8_bkup_vbtictlr_mask_t = 0x02;
pub const k_ra8_bkup_vbtictlr_mask_vch2inen: ra8_bkup_vbtictlr_mask_t = 0x04;
pub const k_ra8_bkup_vbtictlr_mask_all: ra8_bkup_vbtictlr_mask_t = 0x07;

pub const ra8_bkup_vbtictlr2_mask_t = u8;
pub const k_ra8_bkup_vbtictlr2_mask_vch0nce: ra8_bkup_vbtictlr2_mask_t = 0x01;
pub const k_ra8_bkup_vbtictlr2_mask_vch1nce: ra8_bkup_vbtictlr2_mask_t = 0x02;
pub const k_ra8_bkup_vbtictlr2_mask_vch2nce: ra8_bkup_vbtictlr2_mask_t = 0x04;
pub const k_ra8_bkup_vbtictlr2_mask_vch0eg: ra8_bkup_vbtictlr2_mask_t = 0x10;
pub const k_ra8_bkup_vbtictlr2_mask_vch1eg: ra8_bkup_vbtictlr2_mask_t = 0x20;
pub const k_ra8_bkup_vbtictlr2_mask_vch2eg: ra8_bkup_vbtictlr2_mask_t = 0x40;
pub const k_ra8_bkup_vbtictlr2_mask_nce_all: ra8_bkup_vbtictlr2_mask_t = 0x07;
pub const k_ra8_bkup_vbtictlr2_mask_eg_all: ra8_bkup_vbtictlr2_mask_t = 0x70;

pub const ra8_bkup_vbtimonr_mask_t = u8;
pub const k_ra8_bkup_vbtimonr_mask_vch0mon: ra8_bkup_vbtimonr_mask_t = 0x01;
pub const k_ra8_bkup_vbtimonr_mask_vch1mon: ra8_bkup_vbtimonr_mask_t = 0x02;
pub const k_ra8_bkup_vbtimonr_mask_vch2mon: ra8_bkup_vbtimonr_mask_t = 0x04;
pub const k_ra8_bkup_vbtimonr_mask_all: ra8_bkup_vbtimonr_mask_t = 0x07;

pub const ra8_bkup_vbtncwcr_mask_t = u8;
pub const k_ra8_bkup_vbtncwcr_mask_vincw: ra8_bkup_vbtncwcr_mask_t = 0x07;

pub const ra8_bkup_bbfsar_mask_t = u32;
pub const k_ra8_bkup_bbfsar_mask_nonsec0: ra8_bkup_bbfsar_mask_t = 0x01;
pub const k_ra8_bkup_bbfsar_mask_nonsec1: ra8_bkup_bbfsar_mask_t = 0x02;
pub const k_ra8_bkup_bbfsar_mask_nonsec2: ra8_bkup_bbfsar_mask_t = 0x04;
pub const k_ra8_bkup_bbfsar_mask_nonsec3: ra8_bkup_bbfsar_mask_t = 0x08;
pub const k_ra8_bkup_bbfsar_mask_nonsec4: ra8_bkup_bbfsar_mask_t = 0x10;
pub const k_ra8_bkup_bbfsar_mask_nonsec5: ra8_bkup_bbfsar_mask_t = 0x20;
pub const k_ra8_bkup_bbfsar_mask_nonsec6: ra8_bkup_bbfsar_mask_t = 0x40;
pub const k_ra8_bkup_bbfsar_mask_all: ra8_bkup_bbfsar_mask_t = 0x7F;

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
