//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig module facade for `if_ra8_cgc` (zero `export fn`, zero `extern fn`).

const fw_if_api = @import("fw_if_api");
const clock_map_unit = @import("clock_map_unit");
const clock_ops_unit = @import("clock_ops_unit");

pub const Row = clock_map_unit.Row;

pub const abi = struct {
    pub fn fw_clock_ra8_resolve(module: fw_if_api.clock.Module, out_row: ?*Row) u16 {
        return clock_map_unit.fill(module, out_row);
    }

    pub fn fw_clock_ra8_iface() *const fw_if_api.clock.Iface {
        return clock_ops_unit.ifacePtr();
    }

    pub fn fw_clock_ra8_bind(clk: ?*fw_if_api.clock.Clock) u16 {
        return clock_ops_unit.bind(clk);
    }
};
