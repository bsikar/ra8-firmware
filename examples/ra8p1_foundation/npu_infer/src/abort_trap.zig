//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C runtime abort() trap for the TFLite-micro link.

extern fn ra8_fatal_error(tag: [*:0]const u8, msg: [*:0]const u8, err: u32) callconv(.c) noreturn;

pub export fn abort() callconv(.c) noreturn {
    ra8_fatal_error("ABORT", "abort() called -- tflite-micro runtime fault", 0);
}
