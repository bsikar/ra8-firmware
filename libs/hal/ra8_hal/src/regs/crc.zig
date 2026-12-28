//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `crc` peripheral register definitions and MMIO accessors.

pub const Ra8CrcAddr = usize;
pub const k_ra8_crc_base_addr: Ra8CrcAddr = 0x40310000;

pub const Ra8CrcPoly = u8;
pub const k_ra8_crc_poly_none: Ra8CrcPoly = 0;
pub const k_ra8_crc_poly_8: Ra8CrcPoly = 1;
pub const k_ra8_crc_poly_16: Ra8CrcPoly = 2;
pub const k_ra8_crc_poly_16_ccitt: Ra8CrcPoly = 3;
pub const k_ra8_crc_poly_32_ieee802_3: Ra8CrcPoly = 4;
pub const k_ra8_crc_poly_32c_rev: Ra8CrcPoly = 5;

pub const Ra8CrcBitOrder = u8;
pub const k_ra8_crc_lsb_first: Ra8CrcBitOrder = 0;
pub const k_ra8_crc_msb_first: Ra8CrcBitOrder = 1;

pub const RCrcDirUnion = extern union {
    CRCDIR: u32,
    CRCDIR_BY: u8,
};

pub const RCrcDorUnion = extern union {
    CRCDOR: u32,
    CRCDOR_HA: u16,
    CRCDOR_BY: u8,
};

pub const RCrcRegs = extern struct {
    CRCCR0: u8,
    CRCCR1: u8,
    RESERVED: [2]u8,
    dir: RCrcDirUnion,
    dor: RCrcDorUnion,
    SAR: u32,
};

pub inline fn ra8_crc() *volatile RCrcRegs {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_crc_base_addr)));
}

// Phase B compat aliases for external callers outside libs/hal.
pub const ra8_crc_poly_t = Ra8CrcPoly;
