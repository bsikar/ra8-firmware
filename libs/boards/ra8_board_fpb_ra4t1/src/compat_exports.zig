//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! COMPAT(W5C): temporary C-ABI export wrappers for `ra8_board_fpb_ra4t1`
//! kept until `examples/fpb_ra4t1/*` migrate off `extern fn` symbols in W5B/W5C.

const impl = @import("ra8_board_fpb_ra4t1.zig");

pub export fn ra8_board_fpb_ra4t1_init() callconv(.c) void {
    impl.init();
}

pub export fn ra8_board_fpb_ra4t1_led1_toggle() callconv(.c) void {
    impl.led1Toggle();
}

pub export fn ra8_board_fpb_ra4t1_uart_write_str(str: ?[*:0]const u8) callconv(.c) void {
    impl.uartWriteStr(str);
}

pub export fn ra8_board_fpb_ra4t1_uart_write_hex32(value: u32) callconv(.c) void {
    impl.uartWriteHex32(value);
}

pub export fn ra8_board_fpb_ra4t1_uart_write_u32(value: u32) callconv(.c) void {
    impl.uartWriteU32(value);
}

pub export fn ra8_board_fpb_ra4t1_cpuid() callconv(.c) u32 {
    return impl.cpuid();
}

pub export fn ra8_board_fpb_ra4t1_delay_cycles(cycles: u32) callconv(.c) void {
    impl.delayCycles(cycles);
}
