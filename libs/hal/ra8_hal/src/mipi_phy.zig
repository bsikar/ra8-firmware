//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `mipi_phy` (kept external symbols only; pure-Zig implementation in `direct/mipi_phy.zig`).

const options = @import("ra8_hal_options");
const impl = @import("direct/mipi_phy.zig").WithNs(options.periph_ns_alias);
const phy = @import("internal/mipi_phy.zig");

export fn ra8_mipi_phy_init(cfg: ?*const phy.Config) u16 {
    return impl.ra8_mipi_phy_init(cfg);
}

export fn ra8_mipi_phy_deinit() u16 {
    return impl.ra8_mipi_phy_deinit();
}

export fn ra8_mipi_phy_reset() u16 {
    return impl.ra8_mipi_phy_reset();
}

export fn ra8_mipi_phy_get_status(out_mask: ?*u32) u16 {
    return impl.ra8_mipi_phy_get_status(out_mask);
}

export fn ra8_mipi_phy_is_ldo_stable() bool {
    return impl.ra8_mipi_phy_is_ldo_stable();
}

export fn ra8_mipi_phy_is_pll_locked() bool {
    return impl.ra8_mipi_phy_is_pll_locked();
}

export fn ra8_mipi_phy_wait_ready() u16 {
    return impl.ra8_mipi_phy_wait_ready();
}

export fn ra8_mipi_phy_set_lane_count(count: u8) u16 {
    return impl.ra8_mipi_phy_set_lane_count(count);
}

export fn ra8_mipi_phy_get_lane_count() u8 {
    return impl.ra8_mipi_phy_get_lane_count();
}
