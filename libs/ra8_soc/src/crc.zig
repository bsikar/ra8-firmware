//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `crc` peripheral register definitions and MMIO accessors.

pub const ra8_crc_addr_t = usize;
pub const k_ra8_crc_base_addr: ra8_crc_addr_t = 0x40310000;

pub const ra8_crc_poly_t = u8;
pub const k_ra8_crc_poly_none: ra8_crc_poly_t = 0;
pub const k_ra8_crc_poly_8: ra8_crc_poly_t = 1;
pub const k_ra8_crc_poly_16: ra8_crc_poly_t = 2;
pub const k_ra8_crc_poly_16_ccitt: ra8_crc_poly_t = 3;
pub const k_ra8_crc_poly_32_ieee802_3: ra8_crc_poly_t = 4;
pub const k_ra8_crc_poly_32c_rev: ra8_crc_poly_t = 5;

pub const ra8_crc_bit_order_t = u8;
pub const k_ra8_crc_lsb_first: ra8_crc_bit_order_t = 0;
pub const k_ra8_crc_msb_first: ra8_crc_bit_order_t = 1;

pub const r_crc_dir_union_t = extern union {
    CRCDIR: u32,
    CRCDIR_BY: u8,
};

pub const r_crc_dor_union_t = extern union {
    CRCDOR: u32,
    CRCDOR_HA: u16,
    CRCDOR_BY: u8,
};

pub const r_crc_regs_t = extern struct {
    CRCCR0: u8,
    CRCCR1: u8,
    RESERVED: [2]u8,
    dir: r_crc_dir_union_t,
    dor: r_crc_dor_union_t,
    SAR: u32,
};

pub inline fn ra8_crc() *volatile r_crc_regs_t {
    return @ptrFromInt(@as(usize, @intCast(k_ra8_crc_base_addr)));
}
