//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI exports for MIPI D-PHY timing tables and PLL frequency calculation.

const common = @import("abi_common.zig");
const timing = @import("internal/mipi_phy_timing.zig");

extern fn priv_mipi_phy_write_timing(t: *const timing.Timing) void;

export fn priv_mipi_phy_compute_freq(pll: *const timing.Pll, mosc_mhz: u8) u32 {
    return timing.computeFreq(pll, mosc_mhz);
}

export fn priv_mipi_phy_find_timing(mode: u8, pclka_mhz: u8, rate_mbps: u16, out_timing: *timing.Timing) u16 {
    out_timing.* = timing.findTiming(mode, pclka_mhz, rate_mbps) catch |err| switch (err) {
        error.InvalidArg => return common.k_ra8_err_invalid_arg,
        error.NotSupported => return common.k_ra8_err_not_supported,
    };
    return common.k_ra8_ok;
}

export fn ra8_mipi_phy_select_timing(mode: u8, pclka_mhz: u8, rate_mbps: u16, out_timing: ?*timing.Timing) u16 {
    const row = timing.findTiming(mode, pclka_mhz, rate_mbps) catch |err| switch (err) {
        error.InvalidArg => return common.k_ra8_err_invalid_arg,
        error.NotSupported => return common.k_ra8_err_not_supported,
    };
    priv_mipi_phy_write_timing(&row);
    if (out_timing) |out| {
        out.* = row;
    }
    return common.k_ra8_ok;
}
