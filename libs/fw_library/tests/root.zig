//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Aggregated test root for `fw_library` (RA8FW-1780..1786).

comptime {
    _ = @import("search.zig");
    _ = @import("annotations.zig");
    _ = @import("stress_recovery.zig");
}
