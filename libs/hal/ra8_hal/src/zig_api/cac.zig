//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` Clock Frequency Accuracy Measurement Circuit.

const hal_common = @import("../hal_common.zig");
const cac_mod = @import("../internal/cac.zig");

pub const status_none: u8 = 0x00;
pub const status_ferrf: u8 = cac_mod.status_ferrf;
pub const status_mendf: u8 = cac_mod.status_mendf;
pub const status_ovff: u8 = cac_mod.status_ovff;

pub const EventFn = *const fn (ctx: ?*anyopaque, status_mask: u8) callconv(.c) void;

pub inline fn ra8_cac_init(_p0: u16, _p1: u16) u16 {
    const target = @import("../cac.zig").ra8_cac_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_cac_measure(_p0: ?*u16) u16 {
    const target = @import("../cac.zig").ra8_cac_measure;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_cac_deinit() u16 {
    const target = @import("../cac.zig").ra8_cac_deinit;
    return hal_common.coerceRet(u16, target());
}
pub inline fn ra8_cac_get_status(_p0: ?*u8) u16 {
    const target = @import("../cac.zig").ra8_cac_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_cac_clear_status(_p0: u8) u16 {
    const target = @import("../cac.zig").ra8_cac_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_cac_attach_handler(_p0: ?EventFn, _p1: ?*anyopaque) u16 {
    const target = @import("../cac.zig").ra8_cac_attach_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_cac_dispatch() void {
    const target = @import("../cac.zig").ra8_cac_dispatch;
    target();
}
pub inline fn ra8_cac_enter_stop() u16 {
    const target = @import("../cac.zig").ra8_cac_enter_stop;
    return hal_common.coerceRet(u16, target());
}
pub inline fn ra8_cac_exit_stop() u16 {
    const target = @import("../cac.zig").ra8_cac_exit_stop;
    return hal_common.coerceRet(u16, target());
}
