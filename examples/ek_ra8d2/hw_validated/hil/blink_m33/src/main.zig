//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU0 (Cortex-M85 primary core) launcher for the M33 blink template.
//! [Ring 1 / app] {World: S}

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_blink_m33_hil_baud: u32 = 115200;
const s_blink_m33_pass_banner = "blink_m33: m33 released PASS\r\n";

extern var g_ra8_ls_cpu1_mram_start: u32;
extern var g_ra8_ls_cpu1_stack_top: u32;

fn consoleInit() bool {
    const cfg: board.bringup.Cfg = .{ .console_baud = k_blink_m33_hil_baud };
    var out: board.bringup.Rates = .{};
    return board.bringup.run(&cfg, &out) == core.err.ok;
}

fn emitPass() void {
    _ = board.console.write(s_blink_m33_pass_banner);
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
    core.log.emitInfo("M85", "==== RA8D2 dual-core blink template ====");
    core.log.emitInfo("M85", "Cortex-M85 primary core online");

    if (!consoleInit()) {
        core.log.emitInfo("M85", "VCOM console init failed -- HIL banner unavailable");
    }

    core.log.emitInfo("M85", "releasing Cortex-M33 secondary core ...");

    const err = hal.abi.ra8_cpu1_release(&g_ra8_ls_cpu1_mram_start, &g_ra8_ls_cpu1_stack_top);
    core.log.emitInfoVal("M85", "ra8_cpu1_release rc (0 = ok)", err);
    if (err != core.err.ok) {
        core.log.emitInfo("M85", "release FAILED -- halting");
        parkForever();
    }

    core.log.emitInfo("M85", "M33 released -- it now blinks LED1 (BLUE, P600)");
    emitPass();
    core.log.emitInfo("M85", "M85 entering WFI idle -- low-power co-processor model");
    idleForever();
}
