//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! net_pal (ESWM) backend ops for the unified NetX Duo driver.

const std = @import("std");
const fw_core = @import("fw_core");
const ra8_net_pal = @import("ra8_net_pal");
const nt = @import("netx_compat_types");

fn netPalOpen(mac: ?[*]const u8) callconv(.c) u16 {
    const src = mac orelse return fw_core.err.k_ra8_err_null_ptr;
    var desc = std.mem.zeroes(ra8_net_pal.Mac);
    @memcpy(&desc.bytes, src[0..ra8_net_pal.mac_addr_len]);
    return ra8_net_pal.abi.ra8_net_pal_init(&desc);
}

fn netPalClose() callconv(.c) void {
    _ = ra8_net_pal.abi.ra8_net_pal_deinit();
}

fn netPalLinkUp() callconv(.c) bool {
    var state: u8 = ra8_net_pal.link_down;
    if (ra8_net_pal.abi.ra8_net_pal_link_status(&state) != fw_core.err.k_ra8_ok) {
        return false;
    }
    return state == ra8_net_pal.link_up;
}

const k_net_pal_ops: nt.NxNetifBackendOps = .{
    .open = netPalOpen,
    .close = netPalClose,
    .link_up = netPalLinkUp,
    .mtu = 128,
};

pub export fn nx_ether_driver_netif_net_pal_ops() callconv(.c) *const nt.NxNetifBackendOps {
    return &k_net_pal_ops;
}
