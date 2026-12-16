//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NetX Duo over ESP32-C6 provider for `fw_wifi`'s IP hook.

const fw_core = @import("fw_core");
const fw_wifi = @import("fw_wifi");
const nt = @import("netx_compat_types");

fn checkCtx(ctx: *const nt.Ra8IpifWifi) u16 {
    if (ctx.ipif == null or ctx.cfg == null or ctx.link == null) {
        return fw_core.err.k_ra8_err_null_ptr;
    }
    if (ctx.cfg.?.driver) |drv| {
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

    const ctx: *const nt.Ra8IpifWifi = @ptrCast(@alignCast(raw_ctx));
    const checked = checkCtx(ctx);
    if (checked != fw_core.err.k_ra8_ok) return checked;

    var cfg = ctx.cfg.?.*;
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
