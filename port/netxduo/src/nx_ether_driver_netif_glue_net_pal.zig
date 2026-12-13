//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! net_pal (ESWM) backend ops for the unified NetX Duo driver.

const std = @import("std");
const c = @import("c");

fn netPalOpen(mac: [*c]const u8) callconv(.c) c.ra8_err_t {
    var desc = std.mem.zeroes(c.ra8_net_pal_mac_t);
    const src: [*]const u8 = @ptrCast(mac);
    @memcpy(&desc.bytes, src[0..c.k_ra8_net_pal_mac_addr_len]);
    return c.ra8_net_pal_init(&desc);
}

fn netPalClose() callconv(.c) void {
    _ = c.ra8_net_pal_deinit();
}

fn netPalLinkUp() callconv(.c) bool {
    var state: c.ra8_net_pal_link_state_t = c.k_ra8_net_pal_link_down;
    if (c.ra8_net_pal_link_status(&state) != c.k_ra8_ok) {
        return false;
    }
    return state == c.k_ra8_net_pal_link_up;
}

const k_net_pal_ops: c.nx_netif_backend_ops_t = .{
    .open = netPalOpen,
    .close = netPalClose,
    .link_up = netPalLinkUp,
    .mtu = 128,
};

pub export fn nx_ether_driver_netif_net_pal_ops() callconv(.c) *const c.nx_netif_backend_ops_t {
    return &k_net_pal_ops;
}
