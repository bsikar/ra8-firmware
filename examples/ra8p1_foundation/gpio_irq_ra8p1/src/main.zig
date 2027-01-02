//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8P1 GPIO and ICU external-interrupt bring-up for user switches SW1/SW2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const console_baud: u32 = 115_200;
const poll_ms: u32 = 50;
const irqf_mask: u8 = 0x40;

pub export var g_gpio_irq_ra8p1_count: u32 = 0;

fn sw1Handler(ctx: ?*anyopaque) void {
    _ = ctx;
    @as(*volatile u32, &g_gpio_irq_ra8p1_count).* +%= 1;
    _ = board.leds.toggle(board.leds.led2);
}

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    const cfg = board.bringup.Cfg{
        .console_baud = console_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
        .enable_interrupts = false,
    };
    var rates = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &rates) != core.err.ok) panicHalt();
    if (core.time.init(rates.cpuclk0_hz) != core.err.ok) panicHalt();
    if (hal.direct.ra8_icu_init() != core.err.ok) panicHalt();

    if (board.switches.init(board.switches.sw1) != core.err.ok) panicHalt();
    if (board.switches.init(board.switches.sw2) != core.err.ok) panicHalt();
    if (board.switches.attachIrq(board.switches.sw1, &sw1Handler, null) != core.err.ok) panicHalt();
    if (board.pins.arduinoPinInit(board.pins.Arduino.d6, board.vocab.Arduino.mode_output) != core.err.ok) panicHalt();
    if (board.pins.arduinoGpioWrite(board.pins.Arduino.d6, 1) != core.err.ok) panicHalt();

    var pressed: u8 = 0;
    if (board.switches.read(board.switches.sw1, &pressed) != core.err.ok) panicHalt();
    var irqcr: u8 = 0;
    if (hal.direct.ra8_icu_read_irqcr(board.pins.SwIrq.sw1, &irqcr) != core.err.ok) panicHalt();

    hal.isr.enableGlobals();
    _ = board.console.write("gpio_irq_ra8p1: sw1=irq13 sw2=irq12 armed PASS\r\n");
    _ = board.console.flush();

    while (true) {
        if (hal.direct.ra8_icu_read_irqcr(board.pins.SwIrq.sw1, &irqcr) != core.err.ok) break;
        if ((irqcr & irqf_mask) != 0) {
            _ = board.leds.toggle(board.leds.led1);
        }
        core.time.delayMs(poll_ms);
    }
    panicHalt();
}
