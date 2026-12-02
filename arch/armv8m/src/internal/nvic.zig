//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Armv8-M Nested Vectored Interrupt Controller (NVIC) register window.
//!
//! Arm v8-M ARM B3.4 "Nested Vectored Interrupt Controller": the CPU-side
//! interrupt controller at 0xE000E100..0xE000E7FF. The SoC event router
//! (ICU / ELC) stays in ra8_hal; this module owns only the core NVIC lines.
//!
//! On freestanding Armv8-M targets, operations access the architectural SCS
//! MMIO registers directly. On host builds, operations use an in-memory state
//! table so host tests can exercise `arch_irq_*` without unmapped MMIO faults.

const builtin = @import("builtin");

const on_target = builtin.target.os.tag == .freestanding and builtin.cpu.arch == .thumb;

/// Base addresses of the NVIC register banks in the System Control Space.
pub const addr = struct {
    /// Interrupt Set-Enable Registers (ISER0..ISER15, 32 lines per word).
    pub const iser_base: usize = 0xE000_E100;
    /// Interrupt Clear-Enable Registers (ICER0..ICER15).
    pub const icer_base: usize = 0xE000_E180;
    /// Interrupt Set-Pending Registers (ISPR0..ISPR15).
    pub const ispr_base: usize = 0xE000_E200;
    /// Interrupt Active Bit Registers (IABR0..IABR15).
    pub const iabr_base: usize = 0xE000_E300;
    /// Interrupt Priority Registers (IPR0..IPR119, 1 byte per line).
    pub const ipr_base: usize = 0xE000_E400;
};

/// Architectural NVIC limits on Armv8-M (480 external lines, 4 priority bits
/// on RA8D2 CPU0 and CPU1).
pub const limits = struct {
    pub const max_irq: u32 = 480;
    pub const bank_words: usize = max_irq / 32;
    pub const priority_bits: u8 = 4;
    pub const priority_shift: u3 = 8 - priority_bits;
};

/// Host-only simulated NVIC state for off-target builds and unit tests.
const HostState = struct {
    var enabled: [limits.bank_words]u32 = @splat(0);
    var pending: [limits.bank_words]u32 = @splat(0);
    var active: [limits.bank_words]u32 = @splat(0);
    var priority: [limits.max_irq]u8 = @splat(0);
};

/// Word offset from a bit-bank base (ISER/ICER/ISPR/IABR) for `irq`.
pub fn wordOffset(irq: u32) usize {
    return @as(usize, irq >> 5) * @sizeOf(u32);
}

/// Bit mask within a 32-bit NVIC bit-bank word for `irq`.
pub fn bitMask(irq: u32) u32 {
    return @as(u32, 1) << @as(u5, @truncate(irq & 31));
}

/// Clamp and encode a portable 0..255 priority into the high-aligned IPR byte.
/// Armv8-M implements the top `priority_bits` of the 8-bit IPR field; low bits
/// are RAZ/WI.
pub fn encodePriority(priority: u32) u8 {
    const clamped: u8 = if (priority > 255) 255 else @truncate(priority);
    const mask: u8 = @as(u8, 0xFF) << limits.priority_shift;
    return clamped & mask;
}

fn reg32(address: usize) *volatile u32 {
    return @ptrFromInt(address);
}

fn reg8(address: usize) *volatile u8 {
    return @ptrFromInt(address);
}

pub fn enable(irq: u32) void {
    if (irq >= limits.max_irq) return;
    if (comptime on_target) {
        // Arm v8-M ARM B3.4.3 "NVIC_ISERn"
        reg32(addr.iser_base + wordOffset(irq)).* = bitMask(irq);
    } else {
        HostState.enabled[irq >> 5] |= bitMask(irq);
    }
}

pub fn disable(irq: u32) void {
    if (irq >= limits.max_irq) return;
    if (comptime on_target) {
        // Arm v8-M ARM B3.4.4 "NVIC_ICERn"
        reg32(addr.icer_base + wordOffset(irq)).* = bitMask(irq);
    } else {
        HostState.enabled[irq >> 5] &= ~bitMask(irq);
    }
}

pub fn setPending(irq: u32) void {
    if (irq >= limits.max_irq) return;
    if (comptime on_target) {
        // Arm v8-M ARM B3.4.5 "NVIC_ISPRn"
        reg32(addr.ispr_base + wordOffset(irq)).* = bitMask(irq);
    } else {
        HostState.pending[irq >> 5] |= bitMask(irq);
    }
}

pub fn isActive(irq: u32) bool {
    if (irq >= limits.max_irq) return false;
    if (comptime on_target) {
        // Arm v8-M ARM B3.4.7 "NVIC_IABRn"
        return (reg32(addr.iabr_base + wordOffset(irq)).* & bitMask(irq)) != 0;
    } else {
        return (HostState.active[irq >> 5] & bitMask(irq)) != 0;
    }
}

pub fn setPriority(irq: u32, priority: u32) void {
    if (irq >= limits.max_irq) return;
    if (comptime on_target) {
        // Arm v8-M ARM B3.4.8 "NVIC_IPRn"
        reg8(addr.ipr_base + @as(usize, irq)).* = encodePriority(priority);
    } else {
        HostState.priority[irq] = encodePriority(priority);
    }
}
