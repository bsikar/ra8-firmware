//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Typed Zig facade for `ra8_hal` MRAM Read Memory System (MRMS) frequency
//! scaling and prefetch buffer control.

const regs = @import("ra8_regs").mrms;
const mmio = @import("../internal/mmio_bus.zig");

pub const base_addr = regs.ra8_mrms_base_addr;
pub const off_mrcpfb = regs.ra8_mrms_off_mrcpfb;
pub const off_mrcfreq = regs.ra8_mrms_off_mrcfreq;
pub const off_mrefreq = regs.ra8_mrms_off_mrefreq;
pub const mrcfreq_key = regs.ra8_mrcfreq_key;
pub const mrefreq_key = regs.ra8_mrefreq_key;
pub const pfb_disable = regs.ra8_mrcpfb_disable;
pub const pfb_enable = regs.ra8_mrcpfb_enable;
pub const pfb_threshold_mhz = regs.ra8_mrcpfb_threshold_mhz;

pub const DefaultHw = struct {
    pub fn read32(_: DefaultHw, off: usize) u32 {
        return mmio.FixedMmio(base_addr).read32(.{}, off);
    }
    pub fn write32(_: DefaultHw, off: usize, val: u32) void {
        mmio.FixedMmio(base_addr).write32(.{}, off, val);
    }
};

pub inline fn defaultHw() DefaultHw {
    return .{};
}

pub inline fn encodeReadFreq(mhz: u32) u32 {
    return mrcfreq_key | (mhz & 0x00FF_FFFF);
}

pub inline fn encodeEraseFreq(mhz: u32) u32 {
    return mrefreq_key | (mhz & 0x00FF_FFFF);
}

pub inline fn pfbShouldEnable(mhz: u32) bool {
    return mhz > pfb_threshold_mhz;
}

pub fn setReadFreqMhz(hw: anytype, mhz: u32) void {
    hw.write32(off_mrcfreq, encodeReadFreq(mhz));
}

pub fn setEraseFreqMhz(hw: anytype, mhz: u32) void {
    hw.write32(off_mrefreq, encodeEraseFreq(mhz));
}

pub fn setPrefetchBuffer(hw: anytype, enable: bool) void {
    hw.write32(off_mrcpfb, if (enable) pfb_enable else pfb_disable);
}

pub fn setReadFreqMhzHw(mhz: u32) void {
    setReadFreqMhz(defaultHw(), mhz);
}

pub fn setEraseFreqMhzHw(mhz: u32) void {
    setEraseFreqMhz(defaultHw(), mhz);
}

pub fn setPrefetchBufferHw(enable: bool) void {
    setPrefetchBuffer(defaultHw(), enable);
}
