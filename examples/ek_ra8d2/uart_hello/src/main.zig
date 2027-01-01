//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! UART "hello world" HIL test for EK-RA8D2 (SCI8 @ 115200).

const board = @import("ra8_board");
const hal = @import("ra8_hal");
const core = @import("fw_core");

const ok: u16 = 0;
const led1_id: u8 = 0;
const uart_hello_baud: u32 = 115200;
const uart_hello_period_ms: u32 = 1000;
const greeting = "hello, ra8d2!\r\n";

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    const cfg: board.bringup.Cfg = .{
        .console_baud = uart_hello_baud,
        .leds_mask = board.bringup.Leds.led1,
        .enable_interrupts = false,
    };
    var rates: board.bringup.Rates = .{ .cpuclk0_hz = 0, .pclka_hz = 0 };
    if (board.bringup.run(&cfg, &rates) != ok) panicHalt();
    hal.isr.enableGlobals();

    while (true) {
        _ = board.console.write(greeting);
        if (board.leds.toggle(led1_id) != ok) break;
        core.time.delayMs(uart_hello_period_ms);
    }
    panicHalt();
}
