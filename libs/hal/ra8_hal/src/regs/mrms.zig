//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Zig RA8 `mrms` peripheral register definitions and MMIO accessors.

pub const Ra8MrmsAddr = usize;
pub const ra8_mrms_base_addr: Ra8MrmsAddr = 0x4013C000;
pub const ra8_mrms_ns_base_addr: Ra8MrmsAddr = 0x5013C000;

pub const Ra8MrmsOffset = u16;
pub const ra8_mrms_off_mrcpfb: Ra8MrmsOffset = 0x000;
pub const ra8_mrms_off_mrcfreq: Ra8MrmsOffset = 0x004;
pub const ra8_mrms_off_mrefreq: Ra8MrmsOffset = 0x008;

pub const Ra8MrmsKey = u32;
pub const ra8_mrcfreq_key: Ra8MrmsKey = 0x1E000000;
pub const ra8_mrefreq_key: Ra8MrmsKey = 0xE1000000;

pub const Ra8MrmsPfb = u32;
pub const ra8_mrcpfb_disable: Ra8MrmsPfb = 0x00000000;
pub const ra8_mrcpfb_enable: Ra8MrmsPfb = 0x00000001;

pub const Ra8MrmsPfbThreshold = u32;
pub const ra8_mrcpfb_threshold_mhz: Ra8MrmsPfbThreshold = 100;

pub inline fn ra8_mrms_mrcpfb() *volatile u32 {
    return @ptrFromInt(@as(usize, (ra8_mrms_base_addr + ra8_mrms_off_mrcpfb)));
}

pub inline fn ra8_mrms_mrcfreq() *volatile u32 {
    return @ptrFromInt(@as(usize, (ra8_mrms_base_addr + ra8_mrms_off_mrcfreq)));
}

pub inline fn ra8_mrms_mrefreq() *volatile u32 {
    return @ptrFromInt(@as(usize, (ra8_mrms_base_addr + ra8_mrms_off_mrefreq)));
}
