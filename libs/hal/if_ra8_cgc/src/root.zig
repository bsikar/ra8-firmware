//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root for `if_ra8_cgc`, the RA8 chip adapter behind `fw_if_clock`.

pub const clock_map_unit = @import("clock_map_unit");
pub const clock_ops_unit = @import("clock_ops_unit");
pub const clock_map = @import("clock_map");

test {
    _ = clock_map;
}
