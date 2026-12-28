//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary C-ABI compatibility exports for `if_ra8_cgc` (needed by
//! `tests/support/zig/core_if_api.zig` until W5B/W5C).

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
