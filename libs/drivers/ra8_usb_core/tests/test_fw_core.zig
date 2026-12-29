//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig host test double for `fw_core` used by `ra8_usb_core` unit tests.

const real = @import("real_fw_core");

pub const err = real.err;

pub const log = struct {
    pub fn emitInfo(_: [*:0]const u8, _: [*:0]const u8) void {}
    pub fn emitError(_: [*:0]const u8, _: [*:0]const u8) void {}
};

pub const time = struct {
    pub fn setUsbHook(_: ?*const fn () void) void {}
};
