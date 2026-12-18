//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `dac_b` peripheral register definitions and MMIO accessors.

pub const ra8_dac_b_addr_t = usize;
pub const k_ra8_dac_b0_base_addr: ra8_dac_b_addr_t = 0x40233000;
pub const k_ra8_dac_b1_base_addr: ra8_dac_b_addr_t = 0x40233100;

pub const ra8_dac_b_limits_t = u16;
pub const k_ra8_dac_b_channel_count: ra8_dac_b_limits_t = 2;
pub const k_ra8_dac_b_stride: ra8_dac_b_limits_t = 0x100;
pub const k_ra8_dac_b_max_value: ra8_dac_b_limits_t = 4095;

pub const ra8_dacr0_bit_t = u8;
pub const k_ra8_dacr0_bit_dacen: ra8_dacr0_bit_t = 0;
pub const k_ra8_dacr0_bit_dae: ra8_dacr0_bit_t = 15;
pub const k_ra8_dacr0_bit_daoutdis: ra8_dacr0_bit_t = 31;

pub const ra8_dacr0_mask_t = u32;
pub const k_ra8_dacr0_mask_dacen: ra8_dacr0_mask_t = 0x00000001;
pub const k_ra8_dacr0_mask_dae: ra8_dacr0_mask_t = 0x00008000;
pub const k_ra8_dacr0_mask_daoutdis: ra8_dacr0_mask_t = 0x80000000;

pub const ra8_dacr1_bit_t = u8;
pub const k_ra8_dacr1_bit_dpsel: ra8_dacr1_bit_t = 16;

pub const ra8_dacr1_mask_t = u32;
pub const k_ra8_dacr1_mask_dpsel: ra8_dacr1_mask_t = 0x00010000;

pub const ra8_dacr2_bit_t = u8;
pub const k_ra8_dacr2_bit_ofssel: ra8_dacr2_bit_t = 8;

pub const ra8_dacr2_mask_t = u32;
pub const k_ra8_dacr2_mask_ofssel: ra8_dacr2_mask_t = 0x00000100;

pub const r_dac_b_regs_t = extern struct {
    DADR: u16,
    reserved_dadr: u16,
    DACR0: u32,
    DACR1: u32,
    DACR2: u32,
};

pub inline fn ra8_dac_b(instance: u8) ?*volatile r_dac_b_regs_t {
    if (@as(u32, @intCast(@as(u16, instance))) >= @as(u32, @intCast(k_ra8_dac_b_channel_count))) return null;
    return @ptrFromInt((@as(usize, k_ra8_dac_b0_base_addr + (instance) * @as(usize, @intCast(k_ra8_dac_b_stride)))));
}
