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

pub extern fn ra8_bscan_init() callconv(.c) u16;
pub extern fn ra8_bscan_deinit() callconv(.c) u16;
pub extern fn ra8_bscan_get_idcode(out: ?*u32) callconv(.c) u16;
pub extern fn ra8_bscan_get_status(out: ?*Status) callconv(.c) u16;
pub extern fn ra8_bscan_clear_status(mask: u32) callconv(.c) u16;
pub extern fn ra8_bscan_set_instruction(instr: u8) callconv(.c) u16;
