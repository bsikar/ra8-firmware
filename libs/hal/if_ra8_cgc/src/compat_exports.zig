//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary C-ABI compatibility exports for `if_ra8_cgc`.
//!
//! W5C wiring note:
//! - In `build/workspace/custom_pkgs.zig` (`buildIfRa8Cgc`), wire `fw_if_api`,
//!   `ra8_hal`, `clock_map`, and `clock_ops` into the `if_ra8_cgc` Zig module
//!   so `src/if_ra8_cgc.zig` calls `clock_ops.ifacePtr()` directly without
//!   `@extern`, migrate `tests/support/zig/core_if_api.zig` + `tests/if/` to
//!   import `if_ra8_cgc`, and delete this file.

pub fn Export(comptime map_unit: type, comptime ops_unit: type) type {
    return struct {
        pub export fn fw_clock_ra8_resolve(module: map_unit.Module, out_row: ?*map_unit.Row) callconv(.c) map_unit.ErrCode {
            return map_unit.fill(module, out_row);
        }

        pub export fn fw_clock_ra8_iface() callconv(.c) *const ops_unit.Iface {
            return ops_unit.ifacePtr();
        }

        pub export fn fw_clock_ra8_bind(clk: ?*ops_unit.Handle) callconv(.c) map_unit.ErrCode {
            return ops_unit.bind(clk);
        }
    };
}
