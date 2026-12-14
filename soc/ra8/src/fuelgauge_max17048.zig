//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `fuelgauge_max17048` peripheral register definitions and MMIO accessors.

pub const ra8_fuelgauge_max17048_addr_t = u8;
pub const k_ra8_fuelgauge_max17048_addr_7b: ra8_fuelgauge_max17048_addr_t = 0x36;

pub const ra8_fuelgauge_max17048_reg_t = u8;
pub const k_ra8_fuelgauge_max17048_reg_vcell: ra8_fuelgauge_max17048_reg_t = 0x02;
pub const k_ra8_fuelgauge_max17048_reg_soc: ra8_fuelgauge_max17048_reg_t = 0x04;
pub const k_ra8_fuelgauge_max17048_reg_mode: ra8_fuelgauge_max17048_reg_t = 0x06;
pub const k_ra8_fuelgauge_max17048_reg_version: ra8_fuelgauge_max17048_reg_t = 0x08;
pub const k_ra8_fuelgauge_max17048_reg_config: ra8_fuelgauge_max17048_reg_t = 0x0C;
pub const k_ra8_fuelgauge_max17048_reg_crate: ra8_fuelgauge_max17048_reg_t = 0x16;

pub const ra8_fuelgauge_max17048_wire_t = u32;
pub const k_ra8_fuelgauge_max17048_reg_ptr_bytes: ra8_fuelgauge_max17048_wire_t = 1;
pub const k_ra8_fuelgauge_max17048_reg_bytes: ra8_fuelgauge_max17048_wire_t = 2;
pub const k_ra8_fuelgauge_max17048_vcell_mv_num: ra8_fuelgauge_max17048_wire_t = 5;
pub const k_ra8_fuelgauge_max17048_vcell_mv_den: ra8_fuelgauge_max17048_wire_t = 64;
