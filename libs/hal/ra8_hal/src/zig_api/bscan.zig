//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` boundary-scan bookkeeping.

const hal_common = @import("../hal_common.zig");
const bscan_mod = @import("../internal/bscan.zig");

pub const jtidr_reset: u32 = bscan_mod.jtidr_reset;
pub const instr_extest: u8 = bscan_mod.instr_extest;
pub const instr_sample_preload: u8 = bscan_mod.instr_sample_preload;
pub const instr_idcode: u8 = bscan_mod.instr_idcode;
pub const instr_clamp: u8 = bscan_mod.instr_clamp;
pub const instr_highz: u8 = bscan_mod.instr_highz;
pub const instr_bypass: u8 = bscan_mod.instr_bypass;

pub const Status = bscan_mod.Status;

pub inline fn ra8_bscan_init() u16 {
    const target = @import("../bscan.zig").ra8_bscan_init;
    return hal_common.coerceRet(u16, target());
}
pub inline fn ra8_bscan_deinit() u16 {
    const target = @import("../bscan.zig").ra8_bscan_deinit;
    return hal_common.coerceRet(u16, target());
}
pub inline fn ra8_bscan_get_idcode(_p0: ?*u32) u16 {
    const target = @import("../bscan.zig").ra8_bscan_get_idcode;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_bscan_get_status(_p0: ?*Status) u16 {
    const target = @import("../bscan.zig").ra8_bscan_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_bscan_clear_status(_p0: u32) u16 {
    const target = @import("../bscan.zig").ra8_bscan_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_bscan_set_instruction(_p0: u8) u16 {
    const target = @import("../bscan.zig").ra8_bscan_set_instruction;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
