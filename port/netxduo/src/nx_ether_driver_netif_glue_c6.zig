//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! c6link backend ops for the unified NetX Duo driver.

const c = @import("c");

fn c6Open(_: [*c]const u8) callconv(.c) c.ra8_err_t {
    return c.k_ra8_ok;
}

const k_c6_ops: c.nx_netif_backend_ops_t = .{
    .open = c6Open,
    .close = null,
    .link_up = null,
    .mtu = 1514,
};

pub export fn nx_ether_driver_netif_c6_ops() callconv(.c) *const c.nx_netif_backend_ops_t {
    return &k_c6_ops;
}
