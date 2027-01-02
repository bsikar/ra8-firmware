//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! What both cores of cpu1_routed_irq agree on (RA8FW-809): the routed event,
//! the registers that route it, and the block in shared SRAM (SRAM1 upper
//! half, the address rtos_cpu1 uses) where CPU1 reports.

const hal = @import("ra8_hal");

/// GPT0 counter overflow (GPT0_COUNTER_OVERFLOW) in the RA8D2 event table.
pub const event: u32 = 0xC1;
/// IELSR.IR: the event latched; write zero to clear.
pub const ielsr_ir: u32 = hal.regs.icu.ra8_ielsr_ir_mask;

const sram = @import("example_helpers").dualcore_sram;
pub const address: usize = sram.address;

pub const Block = extern struct {
    /// CPU1 has linked the event and enabled its NVIC line.
    armed: u32,
    /// CPU1's handler ran.
    irq_count: u32,
};

pub fn block() *volatile Block {
    return sram.block(Block);
}

/// Route `event` to CPU1 via COMMON_ICU INTSELRn.
pub fn routeEventToCpu1() void {
    const intselr_mmio = hal.mmio.FixedMmio(hal.regs.icu.ra8_icu_base_addr + hal.regs.icu.ra8_icu_off_intselr){};
    const off: usize = 4 * (event / 32);
    const bit: u32 = @as(u32, 1) << @intCast(event % 32);
    intselr_mmio.write32(off, intselr_mmio.read32(off) | bit);
}
