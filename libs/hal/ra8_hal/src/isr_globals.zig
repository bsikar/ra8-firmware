//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! HAL exports for ra8_isr_globals_enable/disable (RA8FW-706), moved out of
//! ra8_isr. Prototypes stay in `ra8_isr`.

const builtin = @import("builtin");
const common = @import("hal_common.zig");
const gate = @import("internal/isr_globals.zig");

const hosted = builtin.os.tag != .freestanding;

/// Host seam from ra8_hw_intrinsics; on target those are static inline.
const ra8_hw_irq_enable = common.hwIrqEnable;
const ra8_hw_irq_disable = common.hwIrqDisable;

const Hw = struct {
    pub fn irqEnable() void {
        if (hosted) ra8_hw_irq_enable() else asm volatile ("cpsie i" ::: .{ .memory = true });
    }
    pub fn irqDisable() void {
        if (hosted) ra8_hw_irq_disable() else asm volatile ("cpsid i" ::: .{ .memory = true });
    }
};

pub fn ra8_isr_globals_enable() void {
    gate.enable(Hw);
}

pub fn ra8_isr_globals_disable() void {
    gate.disable(Hw);
}
