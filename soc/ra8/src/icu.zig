//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `icu` peripheral register definitions and MMIO accessors.

pub const ra8_icu_addr_t = usize;
pub const k_ra8_icu_base_addr: ra8_icu_addr_t = 0x40006000;

pub const ra8_icu_limits_t = u16;
pub const k_ra8_icu_num_ielsr: ra8_icu_limits_t = 96;
pub const k_ra8_icu_num_irqs: ra8_icu_limits_t = 32;
pub const k_ra8_icu_irqcra_count: ra8_icu_limits_t = 16;
pub const k_ra8_icu_irqcrb_first: ra8_icu_limits_t = 16;
pub const k_ra8_icu_irqcrb_offset: ra8_icu_limits_t = 4;

pub const ra8_icu_off_t = u32;
pub const k_ra8_icu_off_irqcra0: ra8_icu_off_t = 0x0000;
pub const k_ra8_icu_off_nmicr: ra8_icu_off_t = 0x0010;
pub const k_ra8_icu_off_irqcrb0: ra8_icu_off_t = 0x0014;
pub const k_ra8_icu_off_intselr: ra8_icu_off_t = 0x0040;
pub const k_ra8_icu_off_nmier: ra8_icu_off_t = 0x6100;
pub const k_ra8_icu_off_nmiclr: ra8_icu_off_t = 0x6110;
pub const k_ra8_icu_off_nmisr: ra8_icu_off_t = 0x6120;
pub const k_ra8_icu_off_wupen0: ra8_icu_off_t = 0x61A0;
pub const k_ra8_icu_off_wupen1: ra8_icu_off_t = 0x61A4;
pub const k_ra8_icu_off_dslpwup: ra8_icu_off_t = 0x6210;
pub const k_ra8_icu_off_delsr0: ra8_icu_off_t = 0x6280;
pub const k_ra8_icu_off_ielsr0: ra8_icu_off_t = 0x6300;

pub const ra8_icu_irqmd_t = u8;
pub const k_ra8_icu_irqmd_falling: ra8_icu_irqmd_t = 0;
pub const k_ra8_icu_irqmd_rising: ra8_icu_irqmd_t = 1;
pub const k_ra8_icu_irqmd_both: ra8_icu_irqmd_t = 2;
pub const k_ra8_icu_irqmd_low: ra8_icu_irqmd_t = 3;

pub const ra8_icu_fclksel_t = u8;
pub const k_ra8_icu_fclksel_pclkb: ra8_icu_fclksel_t = 0;
pub const k_ra8_icu_fclksel_pclkb_8: ra8_icu_fclksel_t = 1;
pub const k_ra8_icu_fclksel_pclkb_32: ra8_icu_fclksel_t = 2;
pub const k_ra8_icu_fclksel_pclkb_64: ra8_icu_fclksel_t = 3;

pub const ra8_icu_irqcr_bit_t = u8;
pub const k_ra8_icu_irqcr_bit_fclksel: ra8_icu_irqcr_bit_t = 4;
pub const k_ra8_icu_irqcr_bit_flten: ra8_icu_irqcr_bit_t = 7;

pub const ra8_icu_irqcr_mask_t = u8;
pub const k_ra8_icu_irqcr_mask_irqmd: ra8_icu_irqcr_mask_t = 0x03;
pub const k_ra8_icu_irqcr_mask_fclksel: ra8_icu_irqcr_mask_t = 0x30;
pub const k_ra8_icu_irqcr_mask_flten: ra8_icu_irqcr_mask_t = 0x80;

pub inline fn ra8_icu_nmier() *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_icu_base_addr + k_ra8_icu_off_nmier)));
}

pub inline fn ra8_icu_nmisr() *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_icu_base_addr + k_ra8_icu_off_nmisr)));
}

pub inline fn ra8_icu_nmiclr() *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_icu_base_addr + k_ra8_icu_off_nmiclr)));
}

pub inline fn ra8_icu_nmicr() *volatile u8 {
    return @ptrFromInt(@as(usize, (k_ra8_icu_base_addr + k_ra8_icu_off_nmicr)));
}

pub inline fn ra8_icu_wupen0() *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_icu_base_addr + k_ra8_icu_off_wupen0)));
}

pub inline fn ra8_icu_wupen1() *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_icu_base_addr + k_ra8_icu_off_wupen1)));
}

pub inline fn ra8_icu_delsr(index: u8) ?*volatile u32 {
    const k_ra8_icu_num_delsr: u8 = 8;
    if (index >= k_ra8_icu_num_delsr) return null;
    return @ptrFromInt(k_ra8_icu_base_addr + @as(usize, k_ra8_icu_off_delsr0) + (@as(usize, index) * @sizeOf(u32)));
}

pub inline fn ra8_icu_ielsr(index: u16) ?*volatile u32 {
    if (@as(u32, @intCast(index)) >= @as(u32, @intCast(k_ra8_icu_num_ielsr))) return null;
    return @ptrFromInt((@as(usize, k_ra8_icu_base_addr + k_ra8_icu_off_ielsr0 + (index) * @as(usize, @sizeOf(u32)))));
}

pub inline fn ra8_icu_irqcr(irq_num: u8) ?*volatile u8 {
    if (irq_num >= @as(u8, @intCast(k_ra8_icu_num_irqs))) return null;
    const gap_bytes: usize = if (@as(usize, irq_num) >= @as(usize, k_ra8_icu_irqcrb_first)) @as(usize, k_ra8_icu_irqcrb_offset) else 0;
    return @ptrFromInt(k_ra8_icu_base_addr + @as(usize, k_ra8_icu_off_irqcra0) + @as(usize, irq_num) + gap_bytes);
}

pub const ra8_ielsr_bit_t = u8;
pub const k_ra8_ielsr_iels_shift: ra8_ielsr_bit_t = 0;
pub const k_ra8_ielsr_ir_bit: ra8_ielsr_bit_t = 16;
pub const k_ra8_ielsr_dtce_bit: ra8_ielsr_bit_t = 24;

pub const ra8_ielsr_mask_t = u32;
pub const k_ra8_ielsr_iels_mask: ra8_ielsr_mask_t = 0x000003FF;
pub const k_ra8_ielsr_ir_mask: ra8_ielsr_mask_t = 0x00010000;
pub const k_ra8_ielsr_dtce_mask: ra8_ielsr_mask_t = 0x01000000;
