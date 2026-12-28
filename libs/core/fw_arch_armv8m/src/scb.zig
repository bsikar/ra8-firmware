//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig Armv8-M SCB fault-status, VTOR, and trace-enable helpers.
//! Temporary C-ABI compatibility exports live in `compat_exports.zig`.

const scb = @import("fault_scb");

pub const FaultStatus = scb.FaultStatus;
pub const readFaultStatus = scb.readFaultStatus;
pub const setVtor = scb.setVtor;
pub const getVtor = scb.getVtor;
pub const traceEnabled = scb.traceEnabled;
pub const traceEnable = scb.traceEnable;

pub const ErrorLogFn = *const fn (tag: [*:0]const u8, message: [*:0]const u8) void;
var log_error_hook: ?ErrorLogFn = null;

pub fn setLogErrorHook(hook: ?ErrorLogFn) void {
    log_error_hook = hook;
}

/// Emit an error diagnostic via the injected hook, falling back to weak
/// `ra8_log_emit_error` until W5C wires `fw_core.Logger` directly.
pub fn emitError(tag_str: [*:0]const u8, message: [*:0]const u8) void {
    if (log_error_hook) |hook| {
        hook(tag_str, message);
        return;
    }
    if (comptime !@import("builtin").is_test) {
        const sym = @extern(?*const fn ([*:0]const u8, [*:0]const u8) callconv(.c) void, .{
            .name = "ra8_log_emit_error",
            .linkage = .weak,
        });
        if (sym) |f| f(tag_str, message);
    }
}

const err = struct {
    pub const ok: i32 = 0;
    pub const null_ptr: i32 = 0x504;
};

const tag: [*:0]const u8 = "ra8_scb";

pub fn readFaultStatusCode(out: ?*scb.FaultStatus) i32 {
    const slot = out orelse {
        emitError(tag, "read_fault_status: out");
        return err.null_ptr;
    };
    slot.* = scb.readFaultStatus();
    return err.ok;
}
