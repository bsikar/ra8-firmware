//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA4T1 freestanding blink and UART VCOM smoke firmware.

const board = @import("ra8_board");

const blink_delay_cycles: u32 = 25000;
const uart_report_limit: u32 = 5;

/// External liveness counter incremented on each LED1 toggle (HIL_PROBE_SYMBOL).
export var g_blink_fpb_ra4t1_tick: u32 = 0;
export var g_blink_fpb_ra4t1_err: u32 = 0;

pub fn main() void {
    board.ra8_board_fpb_ra4t1_init();

    const cpuid = board.ra8_board_fpb_ra4t1_cpuid();
    if (cpuid == 0) {
        const err_ptr: *volatile u32 = &g_blink_fpb_ra4t1_err;
        err_ptr.* +%= 1;
    }
    board.ra8_board_fpb_ra4t1_uart_write_str("blink_fpb_ra4t1: boot cpuid=0x");
    board.ra8_board_fpb_ra4t1_uart_write_hex32(cpuid);
    board.ra8_board_fpb_ra4t1_uart_write_str("\r\n");

    const tick_ptr: *volatile u32 = &g_blink_fpb_ra4t1_tick;
    while (true) {
        board.ra8_board_fpb_ra4t1_led1_toggle();
        const tick = tick_ptr.* +% 1;
        tick_ptr.* = tick;
        if (tick <= uart_report_limit) {
            board.ra8_board_fpb_ra4t1_uart_write_str("blink_fpb_ra4t1: tick=");
            board.ra8_board_fpb_ra4t1_uart_write_u32(tick);
            board.ra8_board_fpb_ra4t1_uart_write_str("\r\n");
        }
        board.ra8_board_fpb_ra4t1_delay_cycles(blink_delay_cycles);
    }
}
