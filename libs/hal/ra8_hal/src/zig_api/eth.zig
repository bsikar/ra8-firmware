//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for Ethernet COMA, gPTP, MFWD, and RMAC PHY internals.

const hal_common = @import("../hal_common.zig");
const gptp_mod = @import("../internal/eth_gptp.zig");
const mfwd_mod = @import("../internal/eth_mfwd.zig");

pub const coma = struct {
    pub const EventFn = *const fn (ctx: ?*anyopaque, status_mask: u32) callconv(.c) void;

    pub inline fn ra8_eth_coma_init() u16 {
        const target = @import("../eth_coma.zig").ra8_eth_coma_init;
        return hal_common.coerceRet(u16, target());
    }
    pub inline fn ra8_eth_coma_deinit() u16 {
        const target = @import("../eth_coma.zig").ra8_eth_coma_deinit;
        return hal_common.coerceRet(u16, target());
    }
    pub inline fn ra8_eth_coma_bringup() u16 {
        const target = @import("../eth_coma.zig").ra8_eth_coma_bringup;
        return hal_common.coerceRet(u16, target());
    }
    pub inline fn ra8_eth_coma_get_status(_p0: ?*u32) u16 {
        const target = @import("../eth_coma.zig").ra8_eth_coma_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_eth_coma_clear_status(_p0: u32) u16 {
        const target = @import("../eth_coma.zig").ra8_eth_coma_clear_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_eth_coma_attach_handler(_p0: ?EventFn, _p1: ?*anyopaque) u16 {
        const target = @import("../eth_coma.zig").ra8_eth_coma_attach_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_eth_coma_dispatch() void {
        const target = @import("../eth_coma.zig").ra8_eth_coma_dispatch;
        target();
    }
    pub inline fn ra8_eth_coma_enter_stop() u16 {
        const target = @import("../eth_coma.zig").ra8_eth_coma_enter_stop;
        return hal_common.coerceRet(u16, target());
    }
    pub inline fn ra8_eth_coma_exit_stop() u16 {
        const target = @import("../eth_coma.zig").ra8_eth_coma_exit_stop;
        return hal_common.coerceRet(u16, target());
    }
};

pub const gptp = struct {
    pub const ns_per_sec: u32 = @intCast(gptp_mod.ns_per_sec);
    pub const nsec_max: u32 = gptp_mod.nsec_max;
    pub const sec_max: u64 = gptp_mod.sec_max;

    pub const Cfg = extern struct { clk_hz: u32 };

    pub inline fn ra8_eth_gptp_init(_p0: ?*const Cfg) u16 {
        const target = @import("../eth_gptp.zig").ra8_eth_gptp_init;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_eth_gptp_deinit() u16 {
        const target = @import("../eth_gptp.zig").ra8_eth_gptp_deinit;
        return hal_common.coerceRet(u16, target());
    }
    pub inline fn ra8_eth_gptp_ip_version(_p0: ?*u32) u16 {
        const target = @import("../eth_gptp.zig").ra8_eth_gptp_ip_version;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_eth_gptp_tiv_from_hz(_p0: u32, _p1: ?*u32) u16 {
        const target = @import("../eth_gptp.zig").ra8_eth_gptp_tiv_from_hz;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_eth_gptp_timer_enable(_p0: u8) u16 {
        const target = @import("../eth_gptp.zig").ra8_eth_gptp_timer_enable;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_eth_gptp_timer_disable(_p0: u8) u16 {
        const target = @import("../eth_gptp.zig").ra8_eth_gptp_timer_disable;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_eth_gptp_timer_is_enabled(_p0: u8, _p1: ?*bool) u16 {
        const target = @import("../eth_gptp.zig").ra8_eth_gptp_timer_is_enabled;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_eth_gptp_set_increment(_p0: u8, _p1: u32) u16 {
        const target = @import("../eth_gptp.zig").ra8_eth_gptp_set_increment;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_eth_gptp_get_increment(_p0: u8, _p1: ?*u32) u16 {
        const target = @import("../eth_gptp.zig").ra8_eth_gptp_get_increment;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_eth_gptp_set_offset(_p0: u8, _p1: u64, _p2: u32) u16 {
        const target = @import("../eth_gptp.zig").ra8_eth_gptp_set_offset;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_eth_gptp_get_time(_p0: u8, _p1: ?*u64, _p2: ?*u32) u16 {
        const target = @import("../eth_gptp.zig").ra8_eth_gptp_get_time;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1), hal_common.coerceArg(P[2].?, _p2)));
    }
    pub inline fn ra8_eth_gptp_get_avtp_ns(_p0: u8, _p1: ?*u64) u16 {
        const target = @import("../eth_gptp.zig").ra8_eth_gptp_get_avtp_ns;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_eth_gptp_enter_stop() u16 {
        const target = @import("../eth_gptp.zig").ra8_eth_gptp_enter_stop;
        return hal_common.coerceRet(u16, target());
    }
    pub inline fn ra8_eth_gptp_exit_stop() u16 {
        const target = @import("../eth_gptp.zig").ra8_eth_gptp_exit_stop;
        return hal_common.coerceRet(u16, target());
    }
};

pub const mfwd = struct {
    pub const EventFn = *const fn (ctx: ?*anyopaque, status_mask: u32) callconv(.c) void;

    pub inline fn ra8_eth_mfwd_init() u16 {
        const target = @import("../eth_mfwd.zig").ra8_eth_mfwd_init;
        return hal_common.coerceRet(u16, target());
    }
    pub inline fn ra8_eth_mfwd_deinit() u16 {
        const target = @import("../eth_mfwd.zig").ra8_eth_mfwd_deinit;
        return hal_common.coerceRet(u16, target());
    }
    pub inline fn ra8_eth_mfwd_get_status(_p0: ?*u32) u16 {
        const target = @import("../eth_mfwd.zig").ra8_eth_mfwd_get_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_eth_mfwd_clear_status(_p0: u32) u16 {
        const target = @import("../eth_mfwd.zig").ra8_eth_mfwd_clear_status;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_eth_mfwd_attach_handler(_p0: ?EventFn, _p1: ?*anyopaque) u16 {
        const target = @import("../eth_mfwd.zig").ra8_eth_mfwd_attach_handler;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
    pub inline fn ra8_eth_mfwd_dispatch() void {
        const target = @import("../eth_mfwd.zig").ra8_eth_mfwd_dispatch;
        target();
    }
    pub inline fn ra8_eth_mfwd_enter_stop() u16 {
        const target = @import("../eth_mfwd.zig").ra8_eth_mfwd_enter_stop;
        return hal_common.coerceRet(u16, target());
    }
    pub inline fn ra8_eth_mfwd_exit_stop() u16 {
        const target = @import("../eth_mfwd.zig").ra8_eth_mfwd_exit_stop;
        return hal_common.coerceRet(u16, target());
    }
    pub inline fn ra8_eth_mfwd_set_forwarding_masks(_p0: ?*const [mfwd_mod.port_count]u8) u16 {
        const target = @import("../eth_mfwd.zig").ra8_eth_mfwd_set_forwarding_masks;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0)));
    }
    pub inline fn ra8_eth_mfwd_route_queue(_p0: u8, _p1: u8) u16 {
        const target = @import("../eth_mfwd.zig").ra8_eth_mfwd_route_queue;
        const P = @typeInfo(@TypeOf(target)).@"fn".param_types;
        return hal_common.coerceRet(u16, target(hal_common.coerceArg(P[0].?, _p0), hal_common.coerceArg(P[1].?, _p1)));
    }
};

const rmac_phy_drv_mod = @import("../internal/rmac_phy_drv.zig");
pub const priv_ra8_rmac_phy_internal_speed_ok = rmac_phy_drv_mod.speedOk;
