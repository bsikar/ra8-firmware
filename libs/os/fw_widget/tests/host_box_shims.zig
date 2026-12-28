//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared host shim placeholder for widget render test roots.

/// Kept for compatibility with existing test imports; log errors now route
/// through `tests/test_fw_core.zig`.
pub fn Shims(comptime abi: type) type {
    _ = abi;
    return struct {};
}
