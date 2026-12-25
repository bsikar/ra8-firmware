//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for Ethernet COMA, gPTP, MFWD, and RMAC PHY internals.

const gptp_mod = @import("../internal/eth_gptp.zig");
const mfwd_mod = @import("../internal/eth_mfwd.zig");

pub const coma = struct {
    pub const EventFn = *const fn (ctx: ?*anyopaque, status_mask: u32) callconv(.c) void;

    pub extern fn ra8_eth_coma_init() callconv(.c) u16;
    pub extern fn ra8_eth_coma_deinit() callconv(.c) u16;
    pub extern fn ra8_eth_coma_bringup() callconv(.c) u16;
    pub extern fn ra8_eth_coma_get_status(out_mask: ?*u32) callconv(.c) u16;
    pub extern fn ra8_eth_coma_clear_status(mask: u32) callconv(.c) u16;
    pub extern fn ra8_eth_coma_attach_handler(func: ?EventFn, ctx: ?*anyopaque) callconv(.c) u16;
    pub extern fn ra8_eth_coma_dispatch() callconv(.c) void;
    pub extern fn ra8_eth_coma_enter_stop() callconv(.c) u16;
    pub extern fn ra8_eth_coma_exit_stop() callconv(.c) u16;
};

pub const gptp = struct {
    pub const ns_per_sec: u32 = @intCast(gptp_mod.ns_per_sec);
    pub const nsec_max: u32 = gptp_mod.nsec_max;
    pub const sec_max: u64 = gptp_mod.sec_max;

    pub const Cfg = extern struct { clk_hz: u32 };

    pub extern fn ra8_eth_gptp_init(cfg: ?*const Cfg) callconv(.c) u16;
    pub extern fn ra8_eth_gptp_deinit() callconv(.c) u16;
    pub extern fn ra8_eth_gptp_ip_version(out: ?*u32) callconv(.c) u16;
    pub extern fn ra8_eth_gptp_tiv_from_hz(clk_hz: u32, out: ?*u32) callconv(.c) u16;
    pub extern fn ra8_eth_gptp_timer_enable(timer: u8) callconv(.c) u16;
    pub extern fn ra8_eth_gptp_timer_disable(timer: u8) callconv(.c) u16;
    pub extern fn ra8_eth_gptp_timer_is_enabled(timer: u8, out: ?*bool) callconv(.c) u16;
    pub extern fn ra8_eth_gptp_set_increment(timer: u8, tiv: u32) callconv(.c) u16;
    pub extern fn ra8_eth_gptp_get_increment(timer: u8, out: ?*u32) callconv(.c) u16;
    pub extern fn ra8_eth_gptp_set_offset(timer: u8, sec: u64, nsec: u32) callconv(.c) u16;
    pub extern fn ra8_eth_gptp_get_time(timer: u8, out_sec: ?*u64, out_nsec: ?*u32) callconv(.c) u16;
    pub extern fn ra8_eth_gptp_get_avtp_ns(timer: u8, out: ?*u64) callconv(.c) u16;
    pub extern fn ra8_eth_gptp_enter_stop() callconv(.c) u16;
    pub extern fn ra8_eth_gptp_exit_stop() callconv(.c) u16;
};

pub const mfwd = struct {
    pub const EventFn = *const fn (ctx: ?*anyopaque, status_mask: u32) callconv(.c) void;

    pub extern fn ra8_eth_mfwd_init() callconv(.c) u16;
    pub extern fn ra8_eth_mfwd_deinit() callconv(.c) u16;
    pub extern fn ra8_eth_mfwd_get_status(out_mask: ?*u32) callconv(.c) u16;
    pub extern fn ra8_eth_mfwd_clear_status(mask: u32) callconv(.c) u16;
    pub extern fn ra8_eth_mfwd_attach_handler(func: ?EventFn, ctx: ?*anyopaque) callconv(.c) u16;
    pub extern fn ra8_eth_mfwd_dispatch() callconv(.c) void;
    pub extern fn ra8_eth_mfwd_enter_stop() callconv(.c) u16;
    pub extern fn ra8_eth_mfwd_exit_stop() callconv(.c) u16;
    pub extern fn ra8_eth_mfwd_set_forwarding_masks(port_masks: ?*const [mfwd_mod.port_count]u8) callconv(.c) u16;
    pub extern fn ra8_eth_mfwd_route_queue(port: u8, queue_index: u8) callconv(.c) u16;
};

const rmac_phy_drv_mod = @import("../internal/rmac_phy_drv.zig");
pub fn priv_ra8_rmac_phy_internal_speed_ok(err: u16, reg_value: u16, mask: u16) callconv(.c) bool {
    return rmac_phy_drv_mod.speedOk(err, reg_value, mask);
}
