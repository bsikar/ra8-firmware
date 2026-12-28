//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root of the GENERAL fw_core archive. Temporary C-ABI compatibility exports
//! are isolated in `compat_exports.zig` (to be deleted in W5C).

comptime {
    _ = @import("compat_exports.zig");
}
