//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host test double for `fw_core` used by `ra8_display_pal` unit tests.

pub const log = struct {
    pub const LogFn = *const fn ([*:0]const u8, [*:0]const u8) void;

    pub var on_error: ?LogFn = null;
    pub var on_info: ?LogFn = null;

    pub fn emitError(tag: [*:0]const u8, message: [*:0]const u8) void {
        if (on_error) |cb| cb(tag, message);
    }

    pub fn emitInfo(tag: [*:0]const u8, message: [*:0]const u8) void {
        if (on_info) |cb| cb(tag, message);
    }
};

pub const time = struct {
    pub const DelayMsFn = *const fn (u32) void;
    pub var on_delay_ms: ?DelayMsFn = null;

    pub fn delayMs(ms: u32) void {
        if (on_delay_ms) |cb| cb(ms);
    }
};
