//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU0 (Cortex-M85) launcher for the HAL-based M33 blink.

const std = @import("std");
const core = @import("fw_core");
const hal = @import("ra8_hal");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = core.err.ok;

extern const g_ra8_ls_cpu1_mram_start: u8;
extern const g_ra8_ls_cpu1_stack_top: u8;

fn parkForever() noreturn {
    while (true) {
        asm volatile ("nop");
    }
}

fn idleForever() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    const clk_err = hal.abi.ra8_cgc_init();
    core.log.init();
    core.log.emitInfo("M85", "==== RA8D2 dual-core blink (HAL PCNTR primitive) ====");
    core.log.emitInfo("M85", "Cortex-M85 primary core online");
    if (clk_err != k_ra8_ok) {
        core.log.emitInfo("M85", "clock init failed -- continuing at reset clocks");
    }
    core.log.emitInfo("M85", "releasing Cortex-M33 secondary core ...");
    const err = hal.abi.ra8_cpu1_release(@constCast(&g_ra8_ls_cpu1_mram_start), @constCast(&g_ra8_ls_cpu1_stack_top));
    core.log.emitInfoVal("M85", "ra8_cpu1_release rc (0 = ok)", err);
    if (err != k_ra8_ok) {
        core.log.emitInfo("M85", "release FAILED -- halting");
        parkForever();
    }
    core.log.emitInfo("M85", "M33 released -- it now blinks LED1 via ra8_pcntr_set_output()");
    core.log.emitInfo("M85", "M85 entering WFI idle -- low-power co-processor model");
    idleForever();
}
