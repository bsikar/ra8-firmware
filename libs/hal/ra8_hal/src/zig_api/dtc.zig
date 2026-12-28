//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` Data Transfer Controller (DTC).

const hal_common = @import("../hal_common.zig");
const dtc_mod = @import("../internal/dtc.zig");

pub const unit_byte: u8 = dtc_mod.unit_byte;
pub const unit_half: u8 = dtc_mod.unit_half;
pub const unit_word: u8 = dtc_mod.unit_word;

pub const addr_fixed: u8 = dtc_mod.addr_fixed;
pub const addr_inc: u8 = dtc_mod.addr_inc;

pub const mode_normal: u8 = dtc_mod.mode_normal;
pub const mode_block: u8 = dtc_mod.mode_block;

pub const block_units_max: u16 = dtc_mod.block_units_max;
pub const vector_entries: u16 = dtc_mod.vector_entries;

pub const Ti = extern struct {
    MR: u32 = 0,
    SAR: u32 = 0,
    DAR: u32 = 0,
    CRB: u16 = 0,
    CRA: u16 = 0,
};
pub const TiSlot = extern struct { ti: Ti align(dtc_mod.ti_align) };
pub const VectorTable = extern struct { entry: [vector_entries]u32 align(dtc_mod.table_align) };
pub const Cfg = dtc_mod.Cfg;
pub const EventFn = dtc_mod.EventFn;

pub inline fn ra8_dtc_init(_p0: ?*anyopaque) u16 {
    const target = @import("../dtc.zig").ra8_dtc_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_dtc_deinit() u16 {
    const target = @import("../dtc.zig").ra8_dtc_deinit;
    return hal_common.coerceRet(u16, target());
}
pub inline fn ra8_dtc_enable() u16 {
    const target = @import("../dtc.zig").ra8_dtc_enable;
    return hal_common.coerceRet(u16, target());
}
pub inline fn ra8_dtc_disable() u16 {
    const target = @import("../dtc.zig").ra8_dtc_disable;
    return hal_common.coerceRet(u16, target());
}
pub inline fn ra8_dtc_reconfigure(_p0: ?*anyopaque) u16 {
    const target = @import("../dtc.zig").ra8_dtc_reconfigure;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_dtc_get_status(_p0: ?*u16) u16 {
    const target = @import("../dtc.zig").ra8_dtc_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_dtc_clear_status(_p0: u16) u16 {
    const target = @import("../dtc.zig").ra8_dtc_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_dtc_attach_handler(_p0: ?EventFn, _p1: ?*anyopaque) u16 {
    const target = @import("../dtc.zig").ra8_dtc_attach_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_dtc_dispatch() void {
    const target = @import("../dtc.zig").ra8_dtc_dispatch;
    target();
}
pub inline fn ra8_dtc_describe(_p0: ?*const Cfg, _p1: ?*TiSlot) u16 {
    const target = @import("../dtc.zig").ra8_dtc_describe;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_dtc_bind_activation(_p0: u16, _p1: ?*const Cfg, _p2: ?*TiSlot) u16 {
    const target = @import("../dtc.zig").ra8_dtc_bind_activation;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_dtc_enter_stop() u16 {
    const target = @import("../dtc.zig").ra8_dtc_enter_stop;
    return hal_common.coerceRet(u16, target());
}
pub inline fn ra8_dtc_exit_stop() u16 {
    const target = @import("../dtc.zig").ra8_dtc_exit_stop;
    return hal_common.coerceRet(u16, target());
}
