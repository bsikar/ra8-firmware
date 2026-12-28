//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive C-ABI exports for `mipi_dsi_lanes` (kept external symbols only; pure-Zig implementation in `direct/mipi_dsi_lanes.zig`).

const common = @import("hal_common.zig");
const impl = @import("direct/mipi_dsi_lanes.zig");

pub const ra8_mipi_dsi_continuous_clock_slot = common.SharedVar(bool, "__ra8_hal_mipi_dsi_lanes_ra8_mipi_dsi_continuous_clock", false);
pub const ra8_mipi_dsi_clock_lanes_in_ulps_slot = common.SharedVar(bool, "__ra8_hal_mipi_dsi_lanes_ra8_mipi_dsi_clock_lanes_in_ulps", false);
pub const ra8_mipi_dsi_data_lanes_in_ulps_slot = common.SharedVar(bool, "__ra8_hal_mipi_dsi_lanes_ra8_mipi_dsi_data_lanes_in_ulps", false);

pub fn ra8_mipi_dsi_hs_clock_start() u16 {
    return impl.ra8_mipi_dsi_hs_clock_start();
}
