//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `bscan` peripheral register definitions and MMIO accessors.

pub const ra8_bscan_width_t = u8;
pub const k_ra8_bscan_jtir_bits: ra8_bscan_width_t = 4;
pub const k_ra8_bscan_jtidr_bits: ra8_bscan_width_t = 32;
pub const k_ra8_bscan_jtbpr_bits: ra8_bscan_width_t = 1;

pub const ra8_bscan_reset_t = u32;
pub const k_ra8_bscan_jtir_reset: ra8_bscan_reset_t = 0x0E;
pub const k_ra8_bscan_jtidr_reset: ra8_bscan_reset_t = 0x085DA447;

pub const ra8_bscan_instr_t = u8;
pub const k_ra8_bscan_instr_extest: ra8_bscan_instr_t = 0x0;
pub const k_ra8_bscan_instr_sample_preload: ra8_bscan_instr_t = 0x1;
pub const k_ra8_bscan_instr_idcode: ra8_bscan_instr_t = 0x3;
pub const k_ra8_bscan_instr_clamp: ra8_bscan_instr_t = 0x5;
pub const k_ra8_bscan_instr_highz: ra8_bscan_instr_t = 0x6;
pub const k_ra8_bscan_instr_bypass: ra8_bscan_instr_t = 0xF;

pub const ra8_bscan_pin_t = u8;
pub const k_ra8_bscan_pin_tck: ra8_bscan_pin_t = 0;
pub const k_ra8_bscan_pin_tms: ra8_bscan_pin_t = 1;
pub const k_ra8_bscan_pin_tdi: ra8_bscan_pin_t = 2;
pub const k_ra8_bscan_pin_tdo: ra8_bscan_pin_t = 3;
pub const k_ra8_bscan_pin_count: ra8_bscan_pin_t = 4;
