//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA4T1 freestanding blink and UART VCOM smoke firmware.

extern fn ra8_board_fpb_ra4t1_init() callconv(.c) void;
extern fn ra8_board_fpb_ra4t1_led1_toggle() callconv(.c) void;
extern fn ra8_board_fpb_ra4t1_uart_write_str(str: ?[*:0]const u8) callconv(.c) void;
extern fn ra8_board_fpb_ra4t1_uart_write_hex32(value: u32) callconv(.c) void;
extern fn ra8_board_fpb_ra4t1_uart_write_u32(value: u32) callconv(.c) void;
extern fn ra8_board_fpb_ra4t1_cpuid() callconv(.c) u32;
extern fn ra8_board_fpb_ra4t1_delay_cycles(cycles: u32) callconv(.c) void;

const blink_delay_cycles: u32 = 25000;
const uart_report_limit: u32 = 5;

/// External liveness counter incremented on each LED1 toggle (HIL_PROBE_SYMBOL).
export var g_blink_fpb_ra4t1_tick: u32 = 0;

export fn main() callconv(.c) void {
    ra8_board_fpb_ra4t1_init();

    ra8_board_fpb_ra4t1_uart_write_str("blink_fpb_ra4t1: boot cpuid=0x");
    ra8_board_fpb_ra4t1_uart_write_hex32(ra8_board_fpb_ra4t1_cpuid());
    ra8_board_fpb_ra4t1_uart_write_str("\r\n");

    const tick_ptr: *volatile u32 = &g_blink_fpb_ra4t1_tick;
    while (true) {
        ra8_board_fpb_ra4t1_led1_toggle();
        const tick = tick_ptr.* +% 1;
        tick_ptr.* = tick;
        if (tick <= uart_report_limit) {
            ra8_board_fpb_ra4t1_uart_write_str("blink_fpb_ra4t1: tick=");
            ra8_board_fpb_ra4t1_uart_write_u32(tick);
            ra8_board_fpb_ra4t1_uart_write_str("\r\n");
        }
        ra8_board_fpb_ra4t1_delay_cycles(blink_delay_cycles);
    }
}
