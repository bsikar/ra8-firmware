//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_c6link` backend ops for the unified `ra8_tcpip` netif link driver.

const fw_core = @import("fw_core");
const nt = @import("net_types.zig");

fn c6Open(_: ?[*]const u8) u16 {
    return fw_core.err.ok;
}

const c6_ops: nt.NetifBackendOps = .{
    .open = c6Open,
    .close = null,
    .link_up = null,
    .mtu = 1514,
};

pub fn c6Ops() *const nt.NetifBackendOps {
    return &c6_ops;
}
