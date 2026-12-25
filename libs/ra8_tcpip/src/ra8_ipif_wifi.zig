//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NetX Duo over ESP32-C6 provider for `fw_wifi`'s IP hook.

const std = @import("std");
const fw_core = @import("fw_core");
const fw_wifi = @import("fw_wifi");
const nt = @import("net_types");

fn checkCtx(ctx: *const nt.Ra8IpifWifi) u16 {
    const cfg = ctx.cfg orelse return fw_core.err.k_ra8_err_null_ptr;
    if (ctx.ipif == null or ctx.link == null) {
        return fw_core.err.k_ra8_err_null_ptr;
    }
    if (cfg.driver) |drv| {
        if (drv != &nt.nx_ether_driver_c6) {
            return fw_core.err.k_ra8_err_invalid_arg;
        }
    }
    return fw_core.err.k_ra8_ok;
}

pub export fn ra8_ipif_wifi_bind(
    ip_ctx: ?*anyopaque,
    mac_opt: ?*const fw_wifi.Mac,
    out_opt: ?*fw_wifi.Lease,
) callconv(.c) u16 {
    const raw_ctx = ip_ctx orelse return fw_core.err.k_ra8_err_null_ptr;
    const mac = mac_opt orelse return fw_core.err.k_ra8_err_null_ptr;
    const out = out_opt orelse return fw_core.err.k_ra8_err_null_ptr;
    out.* = .{};

    if (!std.mem.isAligned(@intFromPtr(raw_ctx), @alignOf(nt.Ra8IpifWifi))) {
        return fw_core.err.k_ra8_err_invalid_arg;
    }
    const ctx: *const nt.Ra8IpifWifi = @ptrCast(@alignCast(raw_ctx));
    const checked = checkCtx(ctx);
    if (checked != fw_core.err.k_ra8_ok) return checked;

    const cfg_ptr = ctx.cfg orelse return fw_core.err.k_ra8_err_null_ptr;
    var cfg = cfg_ptr.*;
    cfg.driver = &nt.nx_ether_driver_c6;

    nt.nx_ether_driver_c6_bind(ctx.link);
    nt.nx_ether_driver_c6_set_mac(&mac.octet);

    const up = nt.ra8_ipif_up(ctx.ipif, &cfg);
    if (up != fw_core.err.k_ra8_ok) return up;

    const leased = nt.ra8_ipif_dhcp(ctx.ipif, out);
    if (leased != fw_core.err.k_ra8_ok) {
        _ = nt.ra8_ipif_down(ctx.ipif);
        out.* = .{};
        return leased;
    }
    return fw_core.err.k_ra8_ok;
}
