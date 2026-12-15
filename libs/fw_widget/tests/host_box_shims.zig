//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared host log C-ABI shim for widget render test roots.

/// Registers the host log shim against `abi`.
pub fn Shims(comptime abi: type) type {
    _ = abi;
    return struct {
        comptime {
            _ = &ra8_log_emit_error;
        }

        export fn ra8_log_emit_error(_: [*:0]const u8, _: [*:0]const u8) void {}
    };
}
