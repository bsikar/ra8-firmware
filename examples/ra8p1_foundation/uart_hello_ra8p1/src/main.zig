//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8P1 UART console bring-up and heartbeat example (SCI8 @ 115200).

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const uart_baud: u32 = 115_200;
const period_ms: u32 = 500;

pub export var g_uart_hello_ra8p1_tx_count: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    const cfg = board.bringup.Cfg{
        .console_baud = uart_baud,
        .leds_mask = board.bringup.Leds.led1,
        .enable_interrupts = false,
    };
    var rates = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &rates) != core.err.ok) panicHalt();
    if (core.time.init(rates.cpuclk0_hz) != core.err.ok) panicHalt();

    var info = board.info.BoardInfo{ .name = "", .doc_rev = "", .mcu = "" };
    if (board.info.get(&info) != core.err.ok) panicHalt();
    hal.isr.enableGlobals();

    while (true) {
        if (board.console.write("uart_hello_ra8p1: hello RA8P1 PASS\r\n") != core.err.ok) break;
        _ = board.console.flush();
        @as(*volatile u32, &g_uart_hello_ra8p1_tx_count).* +%= 1;
        if (board.leds.toggle(board.leds.led1) != core.err.ok) break;
        core.time.delayMs(period_ms);
    }
    panicHalt();
}
