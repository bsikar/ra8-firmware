//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//! Pure-Zig RA8 `bscan` peripheral register definitions and MMIO accessors.

pub const Ra8BscanWidth = u8;
pub const k_ra8_bscan_jtir_bits: Ra8BscanWidth = 4;
pub const k_ra8_bscan_jtidr_bits: Ra8BscanWidth = 32;
pub const k_ra8_bscan_jtbpr_bits: Ra8BscanWidth = 1;

pub const Ra8BscanReset = u32;
pub const k_ra8_bscan_jtir_reset: Ra8BscanReset = 0x0E;
pub const k_ra8_bscan_jtidr_reset: Ra8BscanReset = 0x085DA447;

pub const Ra8BscanInstr = u8;
pub const k_ra8_bscan_instr_extest: Ra8BscanInstr = 0x0;
pub const k_ra8_bscan_instr_sample_preload: Ra8BscanInstr = 0x1;
pub const k_ra8_bscan_instr_idcode: Ra8BscanInstr = 0x3;
pub const k_ra8_bscan_instr_clamp: Ra8BscanInstr = 0x5;
pub const k_ra8_bscan_instr_highz: Ra8BscanInstr = 0x6;
pub const k_ra8_bscan_instr_bypass: Ra8BscanInstr = 0xF;

pub const Ra8BscanPin = u8;
pub const k_ra8_bscan_pin_tck: Ra8BscanPin = 0;
pub const k_ra8_bscan_pin_tms: Ra8BscanPin = 1;
pub const k_ra8_bscan_pin_tdi: Ra8BscanPin = 2;
pub const k_ra8_bscan_pin_tdo: Ra8BscanPin = 3;
pub const k_ra8_bscan_pin_count: Ra8BscanPin = 4;
