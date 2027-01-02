//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA8E1 freestanding blink and UART VCOM smoke firmware.

const board = @import("ra8_board");

const blink_delay_cycles: u32 = 50000;
const uart_report_limit: u32 = 5;

/// External liveness counter incremented on each LED1 toggle (HIL_PROBE_SYMBOL).
export var g_blink_fpb_ra8e1_tick: u32 = 0;
export var g_blink_fpb_ra8e1_err: u32 = 0;

pub fn main() void {
    board.init();

    const cpuid = board.cpuid();
    if (cpuid == 0) {
        const err_ptr: *volatile u32 = &g_blink_fpb_ra8e1_err;
        err_ptr.* +%= 1;
    }
    board.uartWriteStr("blink_fpb_ra8e1: boot cpuid=0x");
    board.uartWriteHex32(cpuid);
    board.uartWriteStr("\r\n");

    const tick_ptr: *volatile u32 = &g_blink_fpb_ra8e1_tick;
    while (true) {
        board.led1Toggle();
        const tick = tick_ptr.* +% 1;
        tick_ptr.* = tick;
        if (tick <= uart_report_limit) {
            board.uartWriteStr("blink_fpb_ra8e1: tick=");
            board.uartWriteU32(tick);
            board.uartWriteStr("\r\n");
        }
        board.delayCycles(blink_delay_cycles);
    }
}
