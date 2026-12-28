//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig fatal error handler unit (zero `export fn`, zero `extern fn`).

const fatal = @import("error_fatal");

pub const LogFn = *const fn (tag: [*:0]const u8, message: [*:0]const u8) void;
pub const LogValFn = *const fn (tag: [*:0]const u8, message: [*:0]const u8, value: u32) void;

pub var log_error_hook: ?LogFn = null;
pub var log_error_val_hook: ?LogValFn = null;

const err_label: [*:0]const u8 = "err=";

pub fn fatalError(tag: [*:0]const u8, message: [*:0]const u8, code: u32) noreturn {
    fatal.maskInterrupts();
    if (log_error_hook) |cb| cb(tag, message);
    if (log_error_val_hook) |cb| cb(tag, err_label, code);
    fatal.breakpoint();
    fatal.park();
}
