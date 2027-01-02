//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Renesas Flash Cache (`FCACHE` @ `0x4001_C100`) register map for RA8E1 and
//! RA4T1 (`RA8FW-2475`).

pub const ra8_fcache_base_addr: usize = 0x4001_C100;
pub const ra8_fcache_ns_base_addr: usize = 0x5001_C100;

pub const off_fcachee: usize = 0x0000;
pub const off_fcacheiv: usize = 0x0004;
pub const off_flwt: usize = 0x001C;
pub const off_fcachemc: usize = 0x0020;

pub const fcachee_en: u16 = 1 << 0;
pub const fcacheiv_inv: u16 = 1 << 0;
pub const flwt_max: u8 = 5;

pub inline fn ra8_fcache_reg16(off: usize) *volatile u16 {
    return @ptrFromInt(ra8_fcache_base_addr + off);
}
pub inline fn ra8_fcache_reg8(off: usize) *volatile u8 {
    return @ptrFromInt(ra8_fcache_base_addr + off);
}
