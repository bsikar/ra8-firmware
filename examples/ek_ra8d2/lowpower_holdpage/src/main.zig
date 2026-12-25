//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU0 (Cortex-M85 primary core) image: render page 0, hand off to M33, park.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = core.err.ok;
const k_lowpower_mailbox_addr: usize = 0x2210_0000;
const k_lowpower_magic: u32 = 0x484F4C44;
const k_lowpower_core_m33: u32 = 1;
const k_m85_park_log_every: u32 = 240;
const k_hil_baud: u32 = 115200;
const k_pass_banner = "lowpower_holdpage: m33 hold-page released PASS\r\n";

const LowpowerMailbox = extern struct {
    magic: u32,
    page_num: u32,
    active_core: u32,
    m33_heartbeat: u32,
    sw1_events: u32,
};

extern var g_ra8_ls_cpu1_mram_start: u32;
extern var g_ra8_ls_cpu1_stack_top: u32;

fn lowpowerMailbox() *volatile LowpowerMailbox {
    return @ptrFromInt(k_lowpower_mailbox_addr);
}

fn consoleInit() bool {
    const cfg: board.bringup.Cfg = .{ .console_baud = k_hil_baud };
    var out: board.bringup.Rates = .{};
    return board.bringup.run(&cfg, &out) == k_ra8_ok;
}

fn emitPass() void {
    _ = board.console.write(k_pass_banner);
    _ = board.console.flush();
}

fn renderPage0(mb: *volatile LowpowerMailbox) void {
    mb.magic = 0;
    mb.page_num = 0;
    mb.active_core = k_lowpower_core_m33;
    mb.m33_heartbeat = 0;
    mb.sw1_events = 0;
    asm volatile ("dsb" ::: .{ .memory = true });
    mb.magic = k_lowpower_magic;
    asm volatile ("dsb" ::: .{ .memory = true });
}

fn parkLowPower(mb: *volatile LowpowerMailbox) noreturn {
    var wakes: u32 = 0;
    while (true) {
        asm volatile ("wfi");
        wakes +%= 1;
        if ((wakes % k_m85_park_log_every) == 0) {
            core.log.emitInfoVal("M85", "parked (WFI); M33 hold heartbeat", mb.m33_heartbeat);
        }
    }
}

fn parkForever() noreturn {
    while (true) {
        asm volatile ("nop");
    }
}

pub fn main() void {
    core.log.init();
    core.log.emitInfo("M85", "==== RA8D2 low-power hold-page demo ====");
    core.log.emitInfo("M85", "Cortex-M85 primary core online");
    core.log.emitInfo("M85", "mailbox in shared SRAM at 0x22100000");

    if (!consoleInit()) {
        core.log.emitInfo("M85", "VCOM console init failed -- HIL banner unavailable");
    }

    const mb = lowpowerMailbox();
    renderPage0(mb);
    core.log.emitInfo("M85", "rendered page 0; handing the held page to the M33");

    core.log.emitInfo("M85", "releasing Cortex-M33 secondary core ...");
    const err = hal.abi.ra8_cpu1_release(&g_ra8_ls_cpu1_mram_start, &g_ra8_ls_cpu1_stack_top);
    core.log.emitInfoVal("M85", "ra8_cpu1_release rc (0 = ok)", err);
    if (err != k_ra8_ok) {
        core.log.emitInfo("M85", "release FAILED -- halting");
        parkForever();
    }

    core.log.emitInfo("M85", "low-power: page handed to M33; M85 parking (clock-gated posture)");
    emitPass();
    parkLowPower(mb);
}
