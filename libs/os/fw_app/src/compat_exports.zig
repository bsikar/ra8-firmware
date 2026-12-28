//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Temporary weak `@extern` fallback to `ra8_log_emit_error` for `fw_app`
//! until W5C wires `fw_core.Logger` directly without link-time log symbols.
//! Pure-Zig callers and unit tests inject an `ErrorLogFn` via `setErrorLogHook`
//! with zero `export fn` stubs.

pub const ErrorLogFn = *const fn (tag: [*:0]const u8, message: [*:0]const u8) void;

var error_log_hook: ?ErrorLogFn = null;

pub fn setErrorLogHook(hook: ?ErrorLogFn) void {
    error_log_hook = hook;
}

pub fn emitError(tag: [*:0]const u8, message: [*:0]const u8) void {
    if (error_log_hook) |hook| {
        hook(tag, message);
        return;
    }
    if (comptime !@import("builtin").is_test) {
        const sym = @extern(?*const fn ([*:0]const u8, [*:0]const u8) callconv(.c) void, .{
            .name = "ra8_log_emit_error",
            .linkage = .weak,
        });
        if (sym) |f| f(tag, message);
    }
}
