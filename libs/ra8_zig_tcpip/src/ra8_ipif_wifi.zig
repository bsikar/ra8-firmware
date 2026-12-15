//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NetX Duo over ESP32-C6 provider for `ra8_wifi`'s IP hook.

const std = @import("std");
const c = @import("c");

fn checkCtx(ctx: *const c.ra8_ipif_wifi_t) c.ra8_err_t {
    if (ctx.ipif == null or ctx.cfg == null or ctx.link == null) {
        return c.k_ra8_err_null_ptr;
    }
    if (ctx.cfg.*.driver) |drv| {
        if (drv != &c.nx_ether_driver_c6) {
            return c.k_ra8_err_invalid_arg;
        }
    }
    return c.k_ra8_ok;
}

pub export fn ra8_ipif_wifi_bind(
    ip_ctx: ?*anyopaque,
    mac_opt: ?*const c.ra8_wifi_mac_t,
    out_opt: ?*c.ra8_wifi_lease_t,
) callconv(.c) c.ra8_err_t {
    const raw_ctx = ip_ctx orelse return c.k_ra8_err_null_ptr;
    const mac = mac_opt orelse return c.k_ra8_err_null_ptr;
    const out = out_opt orelse return c.k_ra8_err_null_ptr;
    out.* = std.mem.zeroes(c.ra8_wifi_lease_t);

    const ctx: *const c.ra8_ipif_wifi_t = @ptrCast(@alignCast(raw_ctx));
    const checked = checkCtx(ctx);
    if (checked != c.k_ra8_ok) return checked;

    var cfg = ctx.cfg.*;
    cfg.driver = c.nx_ether_driver_c6;

    c.nx_ether_driver_c6_bind(ctx.link);
    c.nx_ether_driver_c6_set_mac(&mac.octet[0]);

    const up = c.ra8_ipif_up(ctx.ipif, &cfg);
    if (up != c.k_ra8_ok) return up;

    const leased = c.ra8_ipif_dhcp(ctx.ipif, out);
    if (leased != c.k_ra8_ok) {
        _ = c.ra8_ipif_down(ctx.ipif);
        out.* = std.mem.zeroes(c.ra8_wifi_lease_t);
        return leased;
    }
    return c.k_ra8_ok;
}
