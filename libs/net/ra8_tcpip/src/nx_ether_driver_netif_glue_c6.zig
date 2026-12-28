//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! c6link backend ops for the unified NetX Duo driver.

const fw_core = @import("fw_core");
const nt = @import("net_types.zig");

fn c6Open(_: ?[*]const u8) callconv(.c) u16 {
    return fw_core.err.ok;
}

const c6_ops: nt.NxNetifBackendOps = .{
    .open = c6Open,
    .close = null,
    .link_up = null,
    .mtu = 1514,
};

pub fn nx_ether_driver_netif_c6_ops() callconv(.c) *const nt.NxNetifBackendOps {
    return &c6_ops;
}
