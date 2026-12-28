//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Static-archive root for `fw_jpeg`; temporary C-ABI compatibility export is
//! isolated in `compat_exports.zig` (delete alongside this file in W5C). Not
//! imported by the pure-Zig `fw_jpeg` module (`root.zig`) so test fakes never
//! collide.

comptime {
    _ = @import("compat_exports.zig");
}
