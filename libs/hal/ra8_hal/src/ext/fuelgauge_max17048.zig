//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig MAX17048 external fuel-gauge register definitions.

pub const addr_7b: u8 = 0x36;

pub const reg_vcell: u8 = 0x02;
pub const reg_soc: u8 = 0x04;
pub const reg_mode: u8 = 0x06;
pub const reg_version: u8 = 0x08;
pub const reg_config: u8 = 0x0C;
pub const reg_crate: u8 = 0x16;

pub const reg_ptr_bytes: u32 = 1;
pub const reg_bytes: u32 = 2;
pub const vcell_mv_num: u32 = 5;
pub const vcell_mv_den: u32 = 64;

// Compatibility aliases for external callers outside `libs/hal/*`.
pub const k_ra8_fuelgauge_max17048_addr_7b = addr_7b;
pub const k_ra8_fuelgauge_max17048_reg_vcell = reg_vcell;
pub const k_ra8_fuelgauge_max17048_reg_soc = reg_soc;
pub const k_ra8_fuelgauge_max17048_reg_mode = reg_mode;
pub const k_ra8_fuelgauge_max17048_reg_version = reg_version;
pub const k_ra8_fuelgauge_max17048_reg_config = reg_config;
pub const k_ra8_fuelgauge_max17048_reg_crate = reg_crate;
pub const k_ra8_fuelgauge_max17048_reg_ptr_bytes = reg_ptr_bytes;
pub const k_ra8_fuelgauge_max17048_reg_bytes = reg_bytes;
pub const k_ra8_fuelgauge_max17048_vcell_mv_num = vcell_mv_num;
pub const k_ra8_fuelgauge_max17048_vcell_mv_den = vcell_mv_den;
