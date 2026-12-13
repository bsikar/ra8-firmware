// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host-safe definitions of the bare CPU intrinsics (`ra8_hw_intrinsics.h`).

export fn ra8_hw_wfi() callconv(.c) void {}

export fn ra8_hw_dsb() callconv(.c) void {
    asm volatile ("" ::: .{ .memory = true });
}

export fn ra8_hw_isb() callconv(.c) void {
    asm volatile ("" ::: .{ .memory = true });
}

export fn ra8_hw_nop() callconv(.c) void {}

export fn ra8_hw_irq_enable() callconv(.c) void {}

export fn ra8_hw_irq_disable() callconv(.c) void {}

export fn ra8_hw_wait_for_reset() callconv(.c) void {}
