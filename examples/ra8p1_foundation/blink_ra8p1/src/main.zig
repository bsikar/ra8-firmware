//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8P1 build-foundation blink for R7KA8P1KFLCAC.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const blink_cpu_hz_at_reset: u32 = 8_400_000;
const blink_half_period_ms: u32 = 500;

pub export var g_blink_ra8p1_tick: u32 = 0;
pub export var g_blink_ra8p1_err: u32 = 0;

fn blinkPanicHalt() noreturn {
    const err_ptr: *volatile u32 = &g_blink_ra8p1_err;
    err_ptr.* +%= 1;
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    if (core.time.init(blink_cpu_hz_at_reset) != core.err.ok) blinkPanicHalt();
    if (board.leds.init(board.leds.led1) != core.err.ok) blinkPanicHalt();
    hal.isr.enableGlobals();
    while (true) {
        if (board.leds.toggle(board.leds.led1) != core.err.ok) break;
        @as(*volatile u32, &g_blink_ra8p1_tick).* +%= 1;
        core.time.delayMs(blink_half_period_ms);
    }
    blinkPanicHalt();
}
