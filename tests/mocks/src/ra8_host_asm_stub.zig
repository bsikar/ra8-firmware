// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Pure-Zig host stubs for Armv8-M barrier/IRQ helpers (zero `export fn`).

pub fn ra8_hw_wfi() void {}

pub fn ra8_hw_dsb() void {
    asm volatile ("" ::: .{ .memory = true });
}

pub fn ra8_hw_isb() void {
    asm volatile ("" ::: .{ .memory = true });
}

pub fn ra8_hw_nop() void {}

pub fn ra8_hw_irq_enable() void {}

pub fn ra8_hw_irq_disable() void {}

pub fn ra8_hw_wait_for_reset() void {}
