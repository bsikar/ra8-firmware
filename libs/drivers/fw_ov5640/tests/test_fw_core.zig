//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host test double for `fw_core` used by `fw_ov5640` unit tests.

pub const log = struct {
    pub const ErrorFn = *const fn ([*:0]const u8, [*:0]const u8) void;
    pub var on_error: ?ErrorFn = null;

    pub fn emitError(tag: [*:0]const u8, message: [*:0]const u8) void {
        if (on_error) |cb| cb(tag, message);
    }
};
