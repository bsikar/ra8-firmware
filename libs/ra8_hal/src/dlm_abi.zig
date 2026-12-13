//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for DLM status and recoverable lockdown (RA8FW-1530),
//! replacing ra8_dlm.c.

const opts = @import("ra8_hal_options");
const dlm = @import("internal/dlm.zig");

const opt_in: bool = opts.dlm_lockdown_opt_in;

fn defaultRead32(_: ?*anyopaque, addr: usize) callconv(.c) u32 {
    return @as(*const volatile u32, @ptrFromInt(addr)).*;
}

fn defaultWrite32(_: ?*anyopaque, addr: usize, val: u32) callconv(.c) void {
    @as(*volatile u32, @ptrFromInt(addr)).* = val;
}

const default_hw: dlm.DlmHw = .{
    .read32 = defaultRead32,
    .write32 = defaultWrite32,
    .ctx = null,
};

export fn ra8_dlm_is_opt_in_enabled() bool {
    return opt_in;
}

export fn ra8_dlm_default_hw() *const dlm.DlmHw {
    return &default_hw;
}

export fn ra8_dlm_get_status_hw(hw: ?*const dlm.DlmHw, out_status: ?*dlm.DlmStatus) u16 {
    return dlm.getStatusHw(hw, out_status);
}

export fn ra8_dlm_get_status(out_status: ?*dlm.DlmStatus) u16 {
    if (out_status == null) return dlm.null_ptr;
    return dlm.getStatusHw(&default_hw, out_status);
}

export fn ra8_dlm_lockdown_debug_ports_hw(hw: ?*const dlm.DlmHw) u16 {
    return dlm.lockdownDebugPortsHw(hw, opt_in);
}

export fn ra8_dlm_lockdown_debug_ports() u16 {
    if (!opt_in) return dlm.not_supported;
    return dlm.lockdownDebugPortsHw(&default_hw, opt_in);
}

export fn ra8_dlm_transition_recoverable_hw(hw: ?*const dlm.DlmHw, target_state: u8) u16 {
    return dlm.transitionRecoverableHw(hw, target_state, opt_in);
}

export fn ra8_dlm_transition_recoverable(target_state: u8) u16 {
    if (!opt_in) return dlm.not_supported;
    return dlm.transitionRecoverableHw(&default_hw, target_state, opt_in);
}

export fn ra8_dlm_is_debugger_attached_hw(hw: ?*const dlm.DlmHw, out_attached: ?*bool) u16 {
    return dlm.isDebuggerAttachedHw(hw, out_attached);
}

export fn ra8_dlm_is_debugger_attached(out_attached: ?*bool) u16 {
    if (out_attached == null) return dlm.null_ptr;
    return dlm.isDebuggerAttachedHw(&default_hw, out_attached);
}
