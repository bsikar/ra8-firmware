//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `fuelgauge_max17048` peripheral register definitions and MMIO accessors.

pub const Ra8FuelgaugeMax17048Addr = u8;
pub const k_ra8_fuelgauge_max17048_addr_7b: Ra8FuelgaugeMax17048Addr = 0x36;

pub const Ra8FuelgaugeMax17048Reg = u8;
pub const k_ra8_fuelgauge_max17048_reg_vcell: Ra8FuelgaugeMax17048Reg = 0x02;
pub const k_ra8_fuelgauge_max17048_reg_soc: Ra8FuelgaugeMax17048Reg = 0x04;
pub const k_ra8_fuelgauge_max17048_reg_mode: Ra8FuelgaugeMax17048Reg = 0x06;
pub const k_ra8_fuelgauge_max17048_reg_version: Ra8FuelgaugeMax17048Reg = 0x08;
pub const k_ra8_fuelgauge_max17048_reg_config: Ra8FuelgaugeMax17048Reg = 0x0C;
pub const k_ra8_fuelgauge_max17048_reg_crate: Ra8FuelgaugeMax17048Reg = 0x16;

pub const Ra8FuelgaugeMax17048Wire = u32;
pub const k_ra8_fuelgauge_max17048_reg_ptr_bytes: Ra8FuelgaugeMax17048Wire = 1;
pub const k_ra8_fuelgauge_max17048_reg_bytes: Ra8FuelgaugeMax17048Wire = 2;
pub const k_ra8_fuelgauge_max17048_vcell_mv_num: Ra8FuelgaugeMax17048Wire = 5;
pub const k_ra8_fuelgauge_max17048_vcell_mv_den: Ra8FuelgaugeMax17048Wire = 64;
