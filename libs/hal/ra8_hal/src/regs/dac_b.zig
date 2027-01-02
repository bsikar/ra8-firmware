//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Zig RA8 `dac_b` peripheral register definitions and MMIO accessors.

pub const Ra8DacBAddr = usize;
pub const ra8_dac_b0_base_addr: Ra8DacBAddr = 0x40233000;
pub const ra8_dac_b0_ns_base_addr: Ra8DacBAddr = 0x50233000;
pub const ra8_dac_b1_base_addr: Ra8DacBAddr = 0x40233100;
pub const ra8_dac_b1_ns_base_addr: Ra8DacBAddr = 0x50233100;

pub const Ra8DacBLimits = u16;
pub const ra8_dac_b_channel_count: Ra8DacBLimits = 2;
pub const ra8_dac_b_stride: Ra8DacBLimits = 0x100;
pub const ra8_dac_b_max_value: Ra8DacBLimits = 4095;

pub const Ra8Dacr0Bit = u8;
pub const ra8_dacr0_bit_dacen: Ra8Dacr0Bit = 0;
pub const ra8_dacr0_bit_dae: Ra8Dacr0Bit = 15;
pub const ra8_dacr0_bit_daoutdis: Ra8Dacr0Bit = 31;

pub const Ra8Dacr0Mask = u32;
pub const ra8_dacr0_mask_dacen: Ra8Dacr0Mask = 0x00000001;
pub const ra8_dacr0_mask_dae: Ra8Dacr0Mask = 0x00008000;
pub const ra8_dacr0_mask_daoutdis: Ra8Dacr0Mask = 0x80000000;

pub const Ra8Dacr1Bit = u8;
pub const ra8_dacr1_bit_dpsel: Ra8Dacr1Bit = 16;

pub const Ra8Dacr1Mask = u32;
pub const ra8_dacr1_mask_dpsel: Ra8Dacr1Mask = 0x00010000;

pub const Ra8Dacr2Bit = u8;
pub const ra8_dacr2_bit_ofssel: Ra8Dacr2Bit = 8;

pub const Ra8Dacr2Mask = u32;
pub const ra8_dacr2_mask_ofssel: Ra8Dacr2Mask = 0x00000100;

pub const RDacBRegs = extern struct {
    DADR: u16,
    reserved_dadr: u16,
    DACR0: u32,
    DACR1: u32,
    DACR2: u32,
};

pub inline fn ra8_dac_b(instance: u8) ?*volatile RDacBRegs {
    if (@as(u32, @intCast(@as(u16, instance))) >= @as(u32, @intCast(ra8_dac_b_channel_count))) return null;
    return @ptrFromInt((@as(usize, ra8_dac_b0_base_addr + (instance) * @as(usize, @intCast(ra8_dac_b_stride)))));
}
