//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `mrms` peripheral register definitions and MMIO accessors.

pub const ra8_mrms_addr_t = usize;
pub const k_ra8_mrms_base_addr: ra8_mrms_addr_t = 0x4013C000;

pub const ra8_mrms_offset_t = u16;
pub const k_ra8_mrms_off_mrcpfb: ra8_mrms_offset_t = 0x000;
pub const k_ra8_mrms_off_mrcfreq: ra8_mrms_offset_t = 0x004;
pub const k_ra8_mrms_off_mrefreq: ra8_mrms_offset_t = 0x008;

pub const ra8_mrms_key_t = u32;
pub const k_ra8_mrcfreq_key: ra8_mrms_key_t = 0x1E000000;
pub const k_ra8_mrefreq_key: ra8_mrms_key_t = 0xE1000000;

pub const ra8_mrms_pfb_t = u32;
pub const k_ra8_mrcpfb_disable: ra8_mrms_pfb_t = 0x00000000;
pub const k_ra8_mrcpfb_enable: ra8_mrms_pfb_t = 0x00000001;

pub const ra8_mrms_pfb_threshold_t = u32;
pub const k_ra8_mrcpfb_threshold_mhz: ra8_mrms_pfb_threshold_t = 100;

pub inline fn ra8_mrms_mrcpfb() *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_mrms_base_addr + k_ra8_mrms_off_mrcpfb)));
}

pub inline fn ra8_mrms_mrcfreq() *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_mrms_base_addr + k_ra8_mrms_off_mrcfreq)));
}

pub inline fn ra8_mrms_mrefreq() *volatile u32 {
    return @ptrFromInt(@as(usize, (k_ra8_mrms_base_addr + k_ra8_mrms_off_mrefreq)));
}
