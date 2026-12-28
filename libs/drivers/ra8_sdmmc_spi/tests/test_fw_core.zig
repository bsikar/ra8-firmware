//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host test double for `fw_core` used by `ra8_sdmmc_spi` unit tests.

pub const log = struct {
    pub const ErrorFn = *const fn (?[*:0]const u8, ?[*:0]const u8) void;
    pub const ErrorValFn = *const fn (?[*:0]const u8, ?[*:0]const u8, u32) void;

    pub var on_error: ?ErrorFn = null;
    pub var on_error_val: ?ErrorValFn = null;

    pub fn emitError(tag: [*:0]const u8, message: [*:0]const u8) void {
        if (on_error) |cb| cb(tag, message);
    }

    pub fn emitErrorVal(tag: [*:0]const u8, message: [*:0]const u8, value: u32) void {
        if (on_error_val) |cb| cb(tag, message, value);
    }
};
