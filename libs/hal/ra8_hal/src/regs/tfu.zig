//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Renesas Trigonometric Function Unit (`TFU` @ `0x4002_1000`) register map
//! for RA4T1 (`RA8FW-2475`).

pub const ra8_tfu_base_addr: usize = 0x4002_1000;
pub const ra8_tfu_ns_base_addr: usize = 0x5002_1000;

pub const off_trgsts: usize = 0x0008;
pub const off_scdt0: usize = 0x0010;
pub const off_scdt1: usize = 0x0014;
pub const off_atdt0: usize = 0x0018;
pub const off_atdt1: usize = 0x001C;

pub const trgsts_bsy: u8 = 1 << 0;
pub const trgsts_err: u8 = 1 << 1;

pub inline fn ra8_tfu_reg32(off: usize) *volatile u32 {
    return @ptrFromInt(ra8_tfu_base_addr + off);
}
pub inline fn ra8_tfu_reg8(off: usize) *volatile u8 {
    return @ptrFromInt(ra8_tfu_base_addr + off);
}
