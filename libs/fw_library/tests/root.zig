//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Aggregated test root for `fw_library` (RA8FW-1780..1786).

comptime {
    _ = @import("search_test.zig");
    _ = @import("annotations_test.zig");
    _ = @import("export_import_test.zig");
    _ = @import("stress_recovery_test.zig");
}
