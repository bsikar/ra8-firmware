//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `ether_phy` (kept external symbols only; pure-Zig implementation in `direct/ether_phy.zig`).

const impl = @import("direct/ether_phy.zig");
const phy = @import("internal/ether_phy.zig");

export fn ra8_ether_phy_link_status_get(out: ?*phy.Link) u16 {
    return impl.ra8_ether_phy_link_status_get(out);
}
