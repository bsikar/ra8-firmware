//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Renesas `CPU_OCD` (`0x4001_1000`) & CoreSight ETM trace control register
//! definitions (`RA8FW-2469`).

pub const ra8_cpu_ocd_base_addr: usize = 0x4001_1000;
pub const ra8_cpu_ocd_ns_base_addr: usize = 0x5001_1000;
pub const coresight_lar_unlock_key: u32 = 0xC5AC_CE55;

pub const off_mcuctl: usize = 0x0000; // MCU control (EDBGRQ / trace enable)
pub const off_jben: usize = 0x0004; // JTAG/SWD debug bridge enable
pub const off_trclkcr: usize = 0x0010; // CoreSight trace clock control
pub const off_etmcr: usize = 0x0020; // ETM control mirror
pub const off_lar: usize = 0x0FB0; // CoreSight Lock Access Register
pub const off_lsr: usize = 0x0FB4; // CoreSight Lock Status Register

pub const mcuctl_dbgen: u32 = 1 << 0;
pub const mcuctl_treen: u32 = 1 << 4;
pub const trclkcr_en: u32 = 1 << 0;
pub const trclkcr_div_mask: u32 = 0x7 << 4;
pub const lsr_slk_locked: u32 = 1 << 1;

pub inline fn ra8_cpu_ocd_reg32(off: usize) *volatile u32 {
    return @ptrFromInt(ra8_cpu_ocd_base_addr + off);
}
