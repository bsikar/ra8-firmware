//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig API bindings for Ethernet COMA, gPTP, MFWD, and RMAC PHY internals.

const gptp_mod = @import("../internal/eth_gptp.zig");
const mfwd_mod = @import("../internal/eth_mfwd.zig");

pub const coma = struct {
    pub const EventFn = *const fn (ctx: ?*anyopaque, status_mask: u32) void;

    pub const ra8_eth_coma_init = @import("../eth_coma.zig").ra8_eth_coma_init;
    pub const ra8_eth_coma_deinit = @import("../eth_coma.zig").ra8_eth_coma_deinit;
    pub const ra8_eth_coma_bringup = @import("../eth_coma.zig").ra8_eth_coma_bringup;
    pub const ra8_eth_coma_get_status = @import("../eth_coma.zig").ra8_eth_coma_get_status;
    pub const ra8_eth_coma_clear_status = @import("../eth_coma.zig").ra8_eth_coma_clear_status;
    pub const ra8_eth_coma_attach_handler = @import("../eth_coma.zig").ra8_eth_coma_attach_handler;
    pub inline fn ra8_eth_coma_dispatch() void {
        const target = @import("../eth_coma.zig").ra8_eth_coma_dispatch;
        target();
    }
    pub const ra8_eth_coma_enter_stop = @import("../eth_coma.zig").ra8_eth_coma_enter_stop;
    pub const ra8_eth_coma_exit_stop = @import("../eth_coma.zig").ra8_eth_coma_exit_stop;
};

pub const gptp = struct {
    pub const ns_per_sec: u32 = @intCast(gptp_mod.ns_per_sec);
    pub const nsec_max: u32 = gptp_mod.nsec_max;
    pub const sec_max: u64 = gptp_mod.sec_max;

    pub const Cfg = @import("../eth_gptp.zig").Cfg;

    pub const ra8_eth_gptp_init = @import("../eth_gptp.zig").ra8_eth_gptp_init;
    pub const ra8_eth_gptp_deinit = @import("../eth_gptp.zig").ra8_eth_gptp_deinit;
    pub const ra8_eth_gptp_ip_version = @import("../eth_gptp.zig").ra8_eth_gptp_ip_version;
    pub const ra8_eth_gptp_tiv_from_hz = @import("../eth_gptp.zig").ra8_eth_gptp_tiv_from_hz;
    pub const ra8_eth_gptp_timer_enable = @import("../eth_gptp.zig").ra8_eth_gptp_timer_enable;
    pub const ra8_eth_gptp_timer_disable = @import("../eth_gptp.zig").ra8_eth_gptp_timer_disable;
    pub const ra8_eth_gptp_timer_is_enabled = @import("../eth_gptp.zig").ra8_eth_gptp_timer_is_enabled;
    pub const ra8_eth_gptp_set_increment = @import("../eth_gptp.zig").ra8_eth_gptp_set_increment;
    pub const ra8_eth_gptp_get_increment = @import("../eth_gptp.zig").ra8_eth_gptp_get_increment;
    pub const ra8_eth_gptp_set_offset = @import("../eth_gptp.zig").ra8_eth_gptp_set_offset;
    pub const ra8_eth_gptp_get_time = @import("../eth_gptp.zig").ra8_eth_gptp_get_time;
    pub const ra8_eth_gptp_get_avtp_ns = @import("../eth_gptp.zig").ra8_eth_gptp_get_avtp_ns;
    pub const ra8_eth_gptp_enter_stop = @import("../eth_gptp.zig").ra8_eth_gptp_enter_stop;
    pub const ra8_eth_gptp_exit_stop = @import("../eth_gptp.zig").ra8_eth_gptp_exit_stop;
};

pub const mfwd = struct {
    pub const EventFn = *const fn (ctx: ?*anyopaque, status_mask: u32) void;

    pub const ra8_eth_mfwd_init = @import("../eth_mfwd.zig").ra8_eth_mfwd_init;
    pub const ra8_eth_mfwd_deinit = @import("../eth_mfwd.zig").ra8_eth_mfwd_deinit;
    pub const ra8_eth_mfwd_get_status = @import("../eth_mfwd.zig").ra8_eth_mfwd_get_status;
    pub const ra8_eth_mfwd_clear_status = @import("../eth_mfwd.zig").ra8_eth_mfwd_clear_status;
    pub const ra8_eth_mfwd_attach_handler = @import("../eth_mfwd.zig").ra8_eth_mfwd_attach_handler;
    pub inline fn ra8_eth_mfwd_dispatch() void {
        const target = @import("../eth_mfwd.zig").ra8_eth_mfwd_dispatch;
        target();
    }
    pub const ra8_eth_mfwd_enter_stop = @import("../eth_mfwd.zig").ra8_eth_mfwd_enter_stop;
    pub const ra8_eth_mfwd_exit_stop = @import("../eth_mfwd.zig").ra8_eth_mfwd_exit_stop;
    pub const ra8_eth_mfwd_set_forwarding_masks = @import("../eth_mfwd.zig").ra8_eth_mfwd_set_forwarding_masks;
    pub const ra8_eth_mfwd_route_queue = @import("../eth_mfwd.zig").ra8_eth_mfwd_route_queue;
};
