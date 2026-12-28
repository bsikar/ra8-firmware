//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Archive root for `if_ra8_cgc`, the RA8 chip adapter behind the neutral
//! `fw_if_clock` port. Temporary C-ABI compatibility exports are isolated in
//! `compat_exports.zig`.

comptime {
    _ = @import("compat_exports.zig");
}

test {
    _ = @import("clock_map");
}
