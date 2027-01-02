//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig Armv8-M SCB fault-status, VTOR, and trace-enable helpers.

const scb = @import("fault_scb");
const arch_options = @import("arch_options");

pub const bits = scb.bits;
pub const FaultStatus = scb.FaultStatus;
pub const readFaultStatus = scb.readFaultStatus;
pub const setVtor = scb.setVtor;
pub const getVtor = scb.getVtor;
pub const traceEnabled = scb.traceEnabled;
pub const traceEnable = scb.traceEnable;
pub const readCcr = scb.readCcr;
pub const divZeroTrapEnabled = scb.divZeroTrapEnabled;
pub const readFpccr = scb.readFpccr;
pub const enableFpLazyState = scb.enableFpLazyState;
pub const systemReset = scb.systemReset;
pub const nvicEnableIrq = scb.nvicEnableIrq;
pub const nvicDisableIrq = scb.nvicDisableIrq;

pub const ErrorLogFn = *const fn (tag: [*:0]const u8, message: [*:0]const u8) void;
var log_error_hook: ?ErrorLogFn = null;

pub fn setLogErrorHook(hook: ?ErrorLogFn) void {
    log_error_hook = hook;
}

/// Emit an error diagnostic via the injected hook or direct `fw_core.log`.
pub fn emitError(tag_str: [*:0]const u8, message: [*:0]const u8) void {
    if (log_error_hook) |hook| {
        hook(tag_str, message);
        return;
    }
    if (comptime arch_options.has_fw_core) {
        @import("fw_core").log.emitError(tag_str, message);
    }
}

/// Typed status codes mapped to canonical `fw_core.err` values when built
/// inside the workspace (`arch_options.has_fw_core`), or matching standalone
/// `u16` discriminants when `fw_arch_armv8m` is built below Ring 0 without
/// `fw_core`.
pub const StatusCode = enum(u16) {
    ok = if (arch_options.has_fw_core) @import("fw_core").err.ok else 0,
    invalid_arg = if (arch_options.has_fw_core) @import("fw_core").err.invalid_arg else 0x103,
    out_of_range = if (arch_options.has_fw_core) @import("fw_core").err.out_of_range else 0x208,
    null_ptr = if (arch_options.has_fw_core) @import("fw_core").err.null_ptr else 0x504,

    pub inline fn toAbiCode(self: StatusCode) i32 {
        return @backingInt(self);
    }
};

const tag: [*:0]const u8 = "ra8_scb";

pub fn readFaultStatusCode(out: ?*scb.FaultStatus) i32 {
    const slot = out orelse {
        emitError(tag, "read_fault_status: out");
        return StatusCode.null_ptr.toAbiCode();
    };
    slot.* = scb.readFaultStatus();
    return StatusCode.ok.toAbiCode();
}
