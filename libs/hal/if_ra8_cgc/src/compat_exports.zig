//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary C-ABI compatibility exports for `if_ra8_cgc` (needed by
//! `tests/support/zig/core_if_api.zig` until W5B/W5C).
//!
//! W5C wiring note:
//! - In `build/workspace/custom_pkgs.zig` (`buildIfRa8Cgc`), wire `fw_if_api`,
//!   `ra8_hal`, `clock_map`, and `clock_ops` into the `if_ra8_cgc` Zig module
//!   so `src/if_ra8_cgc.zig` calls `clock_ops.ifacePtr()` directly without
//!   `@extern`, migrate `tests/support/zig/core_if_api.zig` + `tests/if/` to
//!   import `if_ra8_cgc`, and delete this file.

const clock_map = @import("clock_map_unit");
const clock_ops = @import("clock_ops_unit");

pub export fn fw_clock_ra8_resolve(module: clock_map.Module, out_row: ?*clock_map.Row) callconv(.c) clock_map.ErrCode {
    return clock_map.fill(module, out_row);
}

pub export fn fw_clock_ra8_iface() callconv(.c) *const clock_ops.Iface {
    return clock_ops.ifacePtr();
}

pub export fn fw_clock_ra8_bind(clk: ?*clock_ops.Handle) callconv(.c) clock_map.ErrCode {
    return clock_ops.bind(clk);
}
