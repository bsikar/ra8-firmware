//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root of the SINGLE archive a freestanding image links: permanent compiler-rt
//! primitives (`freestanding_unit`) plus `compat_exports.zig`.

comptime {
    _ = @import("freestanding_unit");
    _ = @import("compat_exports.zig");
}
