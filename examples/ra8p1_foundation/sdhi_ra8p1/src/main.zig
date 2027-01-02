//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8P1 SDHI1 4-bit pin routing and host controller initialization demo.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const console_baud: u32 = 115_200;
const sdhi_bus_width_4bit: u8 = 4;

pub export var g_sdhi_ra8p1_status: u32 = 0;
pub export var g_sdhi_ra8p1_pass: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    const bcfg = board.bringup.Cfg{
        .console_baud = console_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
        .enable_interrupts = false,
    };
    var rates = board.bringup.Rates{};
    if (board.bringup.run(&bcfg, &rates) != core.err.ok) panicHalt();
    if (core.time.init(rates.cpuclk0_hz) != core.err.ok) panicHalt();
    hal.isr.enableGlobals();

    const pins_ok = board.pins.sdhiInit() == core.err.ok;
    const init_ok = hal.direct.ra8_sdhi_init(board.pins.Sdhi.instance) == core.err.ok;
    const width_ok = hal.direct.ra8_sdhi_set_bus_width(board.pins.Sdhi.instance, sdhi_bus_width_4bit) == core.err.ok;

    var status: u32 = 0;
    const stat_ok = hal.direct.ra8_sdhi_get_status(board.pins.Sdhi.instance, &status) == core.err.ok;
    @as(*volatile u32, &g_sdhi_ra8p1_status).* = status;

    if (pins_ok and init_ok and width_ok and stat_ok) {
        @as(*volatile u32, &g_sdhi_ra8p1_pass).* = 1;
        _ = board.leds.on(board.leds.led1);
        _ = board.console.write("sdhi_ra8p1: sdhi_pins=PASS sdhi_init=PASS\r\n");
    } else {
        _ = board.leds.on(board.leds.led2);
        _ = board.console.write("sdhi_ra8p1: FAIL\r\n");
    }
    _ = board.console.flush();
    panicHalt();
}
