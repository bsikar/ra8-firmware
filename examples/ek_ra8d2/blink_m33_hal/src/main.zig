//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU0 (Cortex-M85) launcher for the HAL-based M33 blink.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = core.err.ok;
const k_hil_baud: u32 = 115200;
const k_pass_banner = "blink_m33_hal: m33 released PASS\r\n";

extern const g_ra8_ls_cpu1_mram_start: u8;
extern const g_ra8_ls_cpu1_stack_top: u8;

fn consoleInit() bool {
    const cfg: board.bringup.Cfg = .{ .console_baud = k_hil_baud };
    var out: board.bringup.Rates = .{};
    return board.bringup.run(&cfg, &out) == k_ra8_ok;
}

fn emitPass() void {
    _ = board.console.write(k_pass_banner);
    _ = board.console.flush();
}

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
    core.log.init();
    core.log.emitInfo("M85", "==== RA8D2 dual-core blink (HAL PCNTR primitive) ====");
    core.log.emitInfo("M85", "Cortex-M85 primary core online");
    if (!consoleInit()) {
        core.log.emitInfo("M85", "VCOM console init failed -- HIL banner unavailable");
    }
    core.log.emitInfo("M85", "releasing Cortex-M33 secondary core ...");
    const err = hal.abi.ra8_cpu1_release(@constCast(&g_ra8_ls_cpu1_mram_start), @constCast(&g_ra8_ls_cpu1_stack_top));
    core.log.emitInfoVal("M85", "ra8_cpu1_release rc (0 = ok)", err);
    if (err != k_ra8_ok) {
        core.log.emitInfo("M85", "release FAILED -- halting");
        parkForever();
    }
    core.log.emitInfo("M85", "M33 released -- it now blinks LED1 via ra8_pcntr_set_output()");
    emitPass();
    core.log.emitInfo("M85", "M85 entering WFI idle -- low-power co-processor model");
    idleForever();
}
