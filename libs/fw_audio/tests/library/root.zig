//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Test umbrella for `fw_audio` library modules (`RA8FW-1695..1701`).
//! Wire with `.addImport("library", library_module)` where `library_module`
//! is rooted at `libs/fw_audio/src/library/root.zig`.

const std = @import("std");

comptime {
    _ = @import("library_test.zig");
}

// --- tests ---

test "library test suite wired" {
    try std.testing.expect(true);
}
