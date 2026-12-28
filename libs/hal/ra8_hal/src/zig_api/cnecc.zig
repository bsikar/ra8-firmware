//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for `ra8_hal` CANFD MRAM ECC (CNECC).

const hal_common = @import("../hal_common.zig");
const cnecc_mod = @import("../internal/cnecc.zig");

pub const InstanceCfg = cnecc_mod.InstanceCfg;
pub const Config = cnecc_mod.Config;
pub const Status = cnecc_mod.Status;
pub const Counters = cnecc_mod.Counters;
pub const Inject = cnecc_mod.Inject;
pub const ErrorFn = cnecc_mod.ErrorFn;

pub inline fn ra8_cnecc_init(_p0: ?*const Config) u16 {
    const target = @import("../cnecc.zig").ra8_cnecc_init;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_cnecc_deinit() u16 {
    const target = @import("../cnecc.zig").ra8_cnecc_deinit;
    return hal_common.coerceRet(u16, target());
}
pub inline fn ra8_cnecc_enable_instance(_p0: u8) u16 {
    const target = @import("../cnecc.zig").ra8_cnecc_enable_instance;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_cnecc_disable_instance(_p0: u8) u16 {
    const target = @import("../cnecc.zig").ra8_cnecc_disable_instance;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_cnecc_enter_standby() u16 {
    const target = @import("../cnecc.zig").ra8_cnecc_enter_standby;
    return hal_common.coerceRet(u16, target());
}
pub inline fn ra8_cnecc_exit_standby() u16 {
    const target = @import("../cnecc.zig").ra8_cnecc_exit_standby;
    return hal_common.coerceRet(u16, target());
}
pub inline fn ra8_cnecc_set_irq_enables(_p0: u8, _p1: bool, _p2: bool) u16 {
    const target = @import("../cnecc.zig").ra8_cnecc_set_irq_enables;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_cnecc_set_correction_permission(_p0: u8, _p1: bool) u16 {
    const target = @import("../cnecc.zig").ra8_cnecc_set_correction_permission;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_cnecc_get_status(_p0: u8, _p1: ?*Status) u16 {
    const target = @import("../cnecc.zig").ra8_cnecc_get_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_cnecc_get_counters(_p0: u8, _p1: ?*Counters) u16 {
    const target = @import("../cnecc.zig").ra8_cnecc_get_counters;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_cnecc_reset_counters(_p0: u8) u16 {
    const target = @import("../cnecc.zig").ra8_cnecc_reset_counters;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_cnecc_set_counter_mirror(_p0: u8, _p1: ?*Counters) u16 {
    const target = @import("../cnecc.zig").ra8_cnecc_set_counter_mirror;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_cnecc_clear_status(_p0: u8) u16 {
    const target = @import("../cnecc.zig").ra8_cnecc_clear_status;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_cnecc_inject_fault(_p0: u8, _p1: ?*const Inject) u16 {
    const target = @import("../cnecc.zig").ra8_cnecc_inject_fault;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_cnecc_test_mode_disable(_p0: u8) u16 {
    const target = @import("../cnecc.zig").ra8_cnecc_test_mode_disable;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_cnecc_test_mode_active(_p0: u8, _p1: ?*bool) u16 {
    const target = @import("../cnecc.zig").ra8_cnecc_test_mode_active;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_cnecc_attach_handler(_p0: ?ErrorFn, _p1: ?*anyopaque) u16 {
    const target = @import("../cnecc.zig").ra8_cnecc_attach_handler;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
}
pub inline fn ra8_cnecc_attach_isr(_p0: u8) u16 {
    const target = @import("../cnecc.zig").ra8_cnecc_attach_isr;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
}
pub inline fn ra8_cnecc_detach_isr() u16 {
    const target = @import("../cnecc.zig").ra8_cnecc_detach_isr;
    return hal_common.coerceRet(u16, target());
}
pub inline fn ra8_cnecc_dispatch(_p0: u8, _p1: bool, _p2: u16) void {
    const target = @import("../cnecc.zig").ra8_cnecc_dispatch;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2));
}
pub inline fn ra8_cnecc_dispatch_overflow(_p0: u8) void {
    const target = @import("../cnecc.zig").ra8_cnecc_dispatch_overflow;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    target(hal_common.coerceArg(P[0].?, _p0));
}
pub inline fn ra8_cnecc_open() u16 {
    const target = @import("../cnecc.zig").ra8_cnecc_open;
    return hal_common.coerceRet(u16, target());
}
pub inline fn ra8_cnecc_compute(_p0: u32, _p1: u32, _p2: ?*u32) u16 {
    const target = @import("../cnecc.zig").ra8_cnecc_compute;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
pub inline fn ra8_cnecc_verify(_p0: u32, _p1: u32, _p2: u32) u16 {
    const target = @import("../cnecc.zig").ra8_cnecc_verify;
    const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
    return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
}
