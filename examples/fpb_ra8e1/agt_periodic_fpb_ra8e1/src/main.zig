//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA8E1 AGT0 periodic underflow verification via `ra8_hal`.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = core.err.ok;
const console_baud: u32 = 115_200;
const agt_channel: u8 = 0;
const agt_reload: u16 = 0x0FFF;
const agt_undf_bit: u8 = 0x20;
const required_ticks: u32 = 3;
const poll_limit: u32 = 500_000;

export var g_agt_ticks: u32 = 0;
export var g_agt_fail: u32 = 0;

fn failHalt(msg: []const u8) noreturn {
    const fp: *volatile u32 = &g_agt_fail;
    fp.* +%= 1;
    _ = board.console.write(msg);
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{
        .console_baud = console_baud,
        .leds_mask = board.bringup.Leds.led1,
    };
    var rates: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &rates) != ok) failHalt("agt_periodic_fpb_ra8e1: FAIL bringup\r\n");
    hal.isr.enableGlobals();

    if (hal.sys.agt.ra8_agt_start_free_run(agt_channel, agt_reload) != ok) {
        failHalt("agt_periodic_fpb_ra8e1: FAIL start\r\n");
    }

    var ticks: u32 = 0;
    while (ticks < required_ticks) {
        var polls: u32 = 0;
        var fired = false;
        while (polls < poll_limit) : (polls += 1) {
            var status: u8 = 0;
            if (hal.sys.agt.ra8_agt_get_status(agt_channel, &status) != ok) {
                failHalt("agt_periodic_fpb_ra8e1: FAIL status\r\n");
            }
            if ((status & agt_undf_bit) != 0) {
                fired = true;
                break;
            }
            core.time.delayMs(1);
        }
        if (!fired) failHalt("agt_periodic_fpb_ra8e1: FAIL timeout\r\n");
        ticks += 1;
        const tp: *volatile u32 = &g_agt_ticks;
        tp.* = ticks;
        _ = board.leds.toggle(board.leds.led1);
        if (hal.sys.agt.ra8_agt_stop(agt_channel) != ok) failHalt("agt_periodic_fpb_ra8e1: FAIL stop\r\n");
        if (ticks < required_ticks) {
            if (hal.sys.agt.ra8_agt_start_free_run(agt_channel, agt_reload) != ok) {
                failHalt("agt_periodic_fpb_ra8e1: FAIL rearm\r\n");
            }
        }
    }

    _ = board.console.write("agt_periodic_fpb_ra8e1: PASS\r\n");
    while (true) {
        _ = board.leds.toggle(board.leds.led1);
        core.time.delayMs(200);
    }
}
