//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Tightly-Coupled Memory (`TCM` @ `0x4001_C800`) wait-state, ECC, and
//! TrustZone security attribution register map (`RA8FW-2469`).

pub const ra8_tcm_base_addr: usize = 0x4001_C800;
pub const ra8_tcm_ns_base_addr: usize = 0x5001_C800;

pub const off_tcmprcr: usize = 0x0000; // TCM register protection (key 0x78)
pub const off_tcmwtcr: usize = 0x0004; // TCM wait-state control
pub const off_tcmeccmode: usize = 0x0010; // ECC operating mode
pub const off_tcmecc1st: usize = 0x0014; // 1-bit ECC error status
pub const off_tcmecc2st: usize = 0x0018; // 2-bit ECC error status
pub const off_tcmecc1stclr: usize = 0x001C; // 1-bit ECC error clear
pub const off_tcmecc2stclr: usize = 0x0020; // 2-bit ECC error clear
pub const off_tcmeccoad: usize = 0x0024; // ECC error operation after detection
pub const off_tcmsar: usize = 0x0040; // TCM security attribution register
pub const off_tcmsabarc: usize = 0x0044; // ITCM/CTCM security boundary address
pub const off_tcmsabars: usize = 0x0048; // DTCM/STCM security boundary address

pub const prcr_key: u8 = 0x78;
pub const prcr_unlock: u8 = prcr_key | 0x01;
pub const prcr_lock: u8 = prcr_key;
pub const ecc_mode_disable: u8 = 0;
pub const ecc_mode_enable_no_correct: u8 = 2;
pub const ecc_mode_enable_correct: u8 = 3;

pub inline fn ra8_tcm_reg32(off: usize) *volatile u32 {
    return @ptrFromInt(ra8_tcm_base_addr + off);
}
pub inline fn ra8_tcm_reg8(off: usize) *volatile u8 {
    return @ptrFromInt(ra8_tcm_base_addr + off);
}
