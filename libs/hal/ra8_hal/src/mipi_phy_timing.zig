//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for MIPI D-PHY timing tables and PLL frequency calculation.

const common = @import("hal_common.zig");
const timing = @import("internal/mipi_phy_timing.zig");

const options = @import("ra8_hal_options");
const alias = @import("internal/periph_alias.zig");
const phy_mod = @import("internal/mipi_phy.zig");

fn priv_mipi_phy_write_timing(t: *const timing.Timing) void {
    const Hw = struct {
        const base: usize = alias.of(phy_mod.base_addr, options.periph_ns_alias);
        pub fn write32(_: @This(), off: usize, val: u32) void {
            @as(*volatile u32, @ptrFromInt(base + off)).* = val;
        }
    };
    phy_mod.writeTiming(Hw{}, t);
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
