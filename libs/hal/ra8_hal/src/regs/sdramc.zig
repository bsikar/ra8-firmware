//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Zig RA8 `sdramc` peripheral register definitions and MMIO accessors.

pub const Ra8SdramcAddr = usize;
pub const ra8_sdramc_base_addr: Ra8SdramcAddr = 0x40003C00;
pub const ra8_sdramc_ns_base_addr: Ra8SdramcAddr = 0x50003C00;
pub const ra8_sdram_base_addr: Ra8SdramcAddr = 0x68000000;
pub const ra8_system_sdckocr_addr: Ra8SdramcAddr = 0x4001E053;
pub const ra8_system_sdckocr_ns_addr: Ra8SdramcAddr = 0x5001E053;

pub const Ra8SdramGeom = u32;
pub const ra8_sdram_size_bytes: Ra8SdramGeom = 0x04000000;

pub const Ra8SdramcOff = u8;
pub const ra8_sdramc_off_sdccr: Ra8SdramcOff = 0x00;
pub const ra8_sdramc_off_sdcmod: Ra8SdramcOff = 0x01;
pub const ra8_sdramc_off_sdamod: Ra8SdramcOff = 0x02;
pub const ra8_sdramc_off_sdself: Ra8SdramcOff = 0x10;
pub const ra8_sdramc_off_sdrfcr: Ra8SdramcOff = 0x14;
pub const ra8_sdramc_off_sdrfen: Ra8SdramcOff = 0x16;
pub const ra8_sdramc_off_sdicr: Ra8SdramcOff = 0x20;
pub const ra8_sdramc_off_sdir: Ra8SdramcOff = 0x24;
pub const ra8_sdramc_off_sdadr: Ra8SdramcOff = 0x40;
pub const ra8_sdramc_off_sdtr: Ra8SdramcOff = 0x44;
pub const ra8_sdramc_off_sdmod: Ra8SdramcOff = 0x48;
pub const ra8_sdramc_off_sdsr: Ra8SdramcOff = 0x50;

pub const RSdramcRegs = extern struct {
    SDCCR: u8,
    SDCMOD: u8,
    SDAMOD: u8,
    _rsv0: [ra8_sdramc_off_sdself - ra8_sdramc_off_sdamod - 1]u8,
    SDSELF: u8,
    _rsv1: [ra8_sdramc_off_sdrfcr - ra8_sdramc_off_sdself - 1]u8,
    SDRFCR: u16,
    SDRFEN: u8,
    _rsv2: [ra8_sdramc_off_sdicr - ra8_sdramc_off_sdrfen - 1]u8,
    SDICR: u8,
    _rsv3: [ra8_sdramc_off_sdir - ra8_sdramc_off_sdicr - 1]u8,
    SDIR: u16,
    _rsv4: [ra8_sdramc_off_sdadr - ra8_sdramc_off_sdir - 2]u8,
    SDADR: u8,
    _rsv5: [ra8_sdramc_off_sdtr - ra8_sdramc_off_sdadr - 1]u8,
    SDTR: u32,
    SDMOD: u16,
    _rsv6: [ra8_sdramc_off_sdsr - ra8_sdramc_off_sdmod - 2]u8,
    SDSR: u8,
};

pub inline fn ra8_sdramc() *volatile RSdramcRegs {
    return @ptrFromInt(@as(usize, @intCast(ra8_sdramc_base_addr)));
}

pub inline fn ra8_sdramc_sdckocr() *volatile u8 {
    return @ptrFromInt(@as(usize, @intCast(ra8_system_sdckocr_addr)));
}
