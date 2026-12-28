//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive root for `if_ra8_cgc`, the RA8 chip adapter behind the neutral
//! `fw_if_clock` port. Temporary C-ABI compatibility exports are isolated in
//! `compat_exports.zig`.

const clock_map_unit = @import("clock_map_unit");
const clock_ops_unit = @import("clock_ops_unit");
const compat = @import("compat_exports.zig");

comptime {
    _ = compat.Export(clock_map_unit, clock_ops_unit);
}

test {
    _ = @import("clock_map");
}
