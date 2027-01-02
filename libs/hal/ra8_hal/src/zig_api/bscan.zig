//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` boundary-scan bookkeeping.

const bscan_mod = @import("../internal/bscan.zig");

pub const jtidr_reset: u32 = bscan_mod.jtidr_reset;
pub const instr_extest: u8 = bscan_mod.instr_extest;
pub const instr_sample_preload: u8 = bscan_mod.instr_sample_preload;
pub const instr_idcode: u8 = bscan_mod.instr_idcode;
pub const instr_clamp: u8 = bscan_mod.instr_clamp;
pub const instr_highz: u8 = bscan_mod.instr_highz;
pub const instr_bypass: u8 = bscan_mod.instr_bypass;

pub const Status = bscan_mod.Status;

pub const ra8_bscan_init = @import("../bscan.zig").ra8_bscan_init;
pub const ra8_bscan_deinit = @import("../bscan.zig").ra8_bscan_deinit;
pub const ra8_bscan_get_idcode = @import("../bscan.zig").ra8_bscan_get_idcode;
pub const ra8_bscan_get_status = @import("../bscan.zig").ra8_bscan_get_status;
pub const ra8_bscan_clear_status = @import("../bscan.zig").ra8_bscan_clear_status;
pub const ra8_bscan_set_instruction = @import("../bscan.zig").ra8_bscan_set_instruction;
