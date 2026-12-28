// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host-safe definitions of the bare CPU intrinsics (`ra8_hw_*`).
//!
//! W5C boundary: all 7 `export fn ra8_hw_*` symbols remain exported because
//! `libs/hal/ra8_hal/src/{direct/{eth_gwca_send,lpm,pdg,reset},hw_lpm,
//! isr_globals,ra8_hal}.zig`, `libs/hal/ra8_mpu/src/compat_exports.zig`, and
//! `libs/security/ra8_nsc/src/ra8_nsc_dualcore.zig` still declare hosted
//! `extern fn ra8_hw_*` seams.

pub export fn ra8_hw_wfi() callconv(.c) void {}

pub export fn ra8_hw_dsb() callconv(.c) void {
    asm volatile ("" ::: .{ .memory = true });
}

pub export fn ra8_hw_isb() callconv(.c) void {
    asm volatile ("" ::: .{ .memory = true });
}

pub export fn ra8_hw_nop() callconv(.c) void {}

pub export fn ra8_hw_irq_enable() callconv(.c) void {}

pub export fn ra8_hw_irq_disable() callconv(.c) void {}

pub export fn ra8_hw_wait_for_reset() callconv(.c) void {}
