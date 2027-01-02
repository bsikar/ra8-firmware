//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Zig RA8 `icu` peripheral register definitions and MMIO accessors.

const common = @import("common.zig");

pub const Ra8IcuAddr = usize;
pub const ra8_icu_base_addr: Ra8IcuAddr = 0x40006000;
pub const ra8_icu_ns_base_addr: Ra8IcuAddr = 0x50006000;

pub const Ra8IcuLimits = u16;
pub const ra8_icu_num_ielsr: Ra8IcuLimits = 96;
pub const ra8_icu_num_irqs: Ra8IcuLimits = 32;
pub const ra8_icu_irqcra_count: Ra8IcuLimits = 16;
pub const ra8_icu_irqcrb_first: Ra8IcuLimits = 16;
pub const ra8_icu_irqcrb_offset: Ra8IcuLimits = 4;
pub const ra8_icu_intselr_count: Ra8IcuLimits = 32;

pub const Ra8IcuOff = u32;
pub const ra8_icu_off_irqcra0: Ra8IcuOff = 0x0000;
pub const ra8_icu_off_nmicr: Ra8IcuOff = 0x0010;
pub const ra8_icu_off_irqcrb0: Ra8IcuOff = 0x0014;
pub const ra8_icu_off_intselr: Ra8IcuOff = 0x0040;
pub const ra8_icu_off_nmier: Ra8IcuOff = 0x6100;
pub const ra8_icu_off_nmiclr: Ra8IcuOff = 0x6110;
pub const ra8_icu_off_nmisr: Ra8IcuOff = 0x6120;
pub const ra8_icu_off_wupen0: Ra8IcuOff = 0x61A0;
pub const ra8_icu_off_wupen1: Ra8IcuOff = 0x61A4;
pub const ra8_icu_off_dslpwup: Ra8IcuOff = 0x6210;
pub const ra8_icu_off_delsr0: Ra8IcuOff = 0x6280;
/// RA8D2/RA8P1-only IELSR0 offset (+0x6300 -> 0x4000_C300, HUM R01UH1065EJ Ch 14.2).
/// RA8E1 and RA4T1 place IELSR0 at +0x0300 (0x4000_6300).
pub const ra8_icu_off_ielsr0: Ra8IcuOff = 0x6300;
pub const ra8e1_icu_off_ielsr0: Ra8IcuOff = 0x0300;
pub const ra4t1_icu_off_ielsr0: Ra8IcuOff = 0x0300;

pub const Ra8IcuIrqmd = u8;
pub const ra8_icu_irqmd_falling: Ra8IcuIrqmd = 0;
pub const ra8_icu_irqmd_rising: Ra8IcuIrqmd = 1;
pub const ra8_icu_irqmd_both: Ra8IcuIrqmd = 2;
pub const ra8_icu_irqmd_low: Ra8IcuIrqmd = 3;

pub const Ra8IcuFclksel = u8;
pub const ra8_icu_fclksel_pclkb: Ra8IcuFclksel = 0;
pub const ra8_icu_fclksel_pclkb_8: Ra8IcuFclksel = 1;
pub const ra8_icu_fclksel_pclkb_32: Ra8IcuFclksel = 2;
pub const ra8_icu_fclksel_pclkb_64: Ra8IcuFclksel = 3;

pub const Ra8IcuIrqcrBit = u8;
pub const ra8_icu_irqcr_bit_fclksel: Ra8IcuIrqcrBit = 4;
pub const ra8_icu_irqcr_bit_flten: Ra8IcuIrqcrBit = 7;

pub const Ra8IcuIrqcrMask = u8;
pub const ra8_icu_irqcr_mask_irqmd: Ra8IcuIrqcrMask = 0x03;
pub const ra8_icu_irqcr_mask_fclksel: Ra8IcuIrqcrMask = 0x30;
pub const ra8_icu_irqcr_mask_flten: Ra8IcuIrqcrMask = 0x80;

pub inline fn ra8_icu_nmier() *volatile u32 {
    return @ptrFromInt(@as(usize, (ra8_icu_base_addr + ra8_icu_off_nmier)));
}

pub inline fn ra8_icu_nmisr() *volatile u32 {
    return @ptrFromInt(@as(usize, (ra8_icu_base_addr + ra8_icu_off_nmisr)));
}

pub inline fn ra8_icu_nmiclr() *volatile u32 {
    return @ptrFromInt(@as(usize, (ra8_icu_base_addr + ra8_icu_off_nmiclr)));
}

pub inline fn ra8_icu_nmicr() *volatile u8 {
    return @ptrFromInt(@as(usize, (ra8_icu_base_addr + ra8_icu_off_nmicr)));
}

pub inline fn ra8_icu_wupen0() *volatile u32 {
    return @ptrFromInt(@as(usize, (ra8_icu_base_addr + ra8_icu_off_wupen0)));
}

pub inline fn ra8_icu_wupen1() *volatile u32 {
    return @ptrFromInt(@as(usize, (ra8_icu_base_addr + ra8_icu_off_wupen1)));
}

pub inline fn ra8_icu_delsr(index: u8) ?*volatile u32 {
    const ra8_icu_num_delsr: u8 = 8;
    if (index >= ra8_icu_num_delsr) return null;
    return @ptrFromInt(ra8_icu_base_addr + @as(usize, ra8_icu_off_delsr0) + (@as(usize, index) * @sizeOf(u32)));
}

pub inline fn ra8_icu_ielsr(index: u16) ?*volatile u32 {
    if (@as(u32, @intCast(index)) >= @as(u32, @intCast(ra8_icu_num_ielsr))) return null;
    return @ptrFromInt((@as(usize, ra8_icu_base_addr + ra8_icu_off_ielsr0 + (index) * @as(usize, @sizeOf(u32)))));
}

/// Device-aware IELSR0 offset (+0x6300 on RA8D2/RA8P1; +0x0300 on RA8E1/RA4T1).
pub inline fn ra8_icu_ielsr_off_for(dev: common.Ra8Device) Ra8IcuOff {
    return switch (dev) {
        .ra8d2, .ra8p1 => ra8_icu_off_ielsr0,
        .ra8e1 => ra8e1_icu_off_ielsr0,
        .ra4t1 => ra4t1_icu_off_ielsr0,
    };
}

/// Device-aware IELSR register pointer (prevents +0x6300 misuse on RA8E1/RA4T1).
pub inline fn ra8_icu_ielsr_for(dev: common.Ra8Device, index: u16) ?*volatile u32 {
    if (@as(u32, @intCast(index)) >= @as(u32, @intCast(ra8_icu_num_ielsr))) return null;
    return @ptrFromInt(ra8_icu_base_addr + @as(usize, ra8_icu_ielsr_off_for(dev)) + (@as(usize, index) * @sizeOf(u32)));
}

/// COMMON_ICU.INTSELRn word pointer (`0x4000_6040 + 4 * word_index`, `word_index < 32`).
pub inline fn ra8_icu_intselr(word_index: u8) ?*volatile u32 {
    if (@as(u16, word_index) >= ra8_icu_intselr_count) return null;
    return @ptrFromInt(ra8_icu_base_addr + @as(usize, ra8_icu_off_intselr) + (@as(usize, word_index) * @sizeOf(u32)));
}

pub inline fn ra8_icu_irqcr(irq_num: u8) ?*volatile u8 {
    if (irq_num >= @as(u8, @intCast(ra8_icu_num_irqs))) return null;
    const gap_bytes: usize = if (@as(usize, irq_num) >= @as(usize, ra8_icu_irqcrb_first)) @as(usize, ra8_icu_irqcrb_offset) else 0;
    return @ptrFromInt(ra8_icu_base_addr + @as(usize, ra8_icu_off_irqcra0) + @as(usize, irq_num) + gap_bytes);
}

pub const Ra8IelsrBit = u8;
pub const ra8_ielsr_iels_shift: Ra8IelsrBit = 0;
pub const ra8_ielsr_ir_bit: Ra8IelsrBit = 16;
pub const ra8_ielsr_dtce_bit: Ra8IelsrBit = 24;

pub const Ra8IelsrMask = u32;
pub const ra8_ielsr_iels_mask: Ra8IelsrMask = 0x000003FF;
pub const ra8_ielsr_ir_mask: Ra8IelsrMask = 0x00010000;
pub const ra8_ielsr_dtce_mask: Ra8IelsrMask = 0x01000000;
