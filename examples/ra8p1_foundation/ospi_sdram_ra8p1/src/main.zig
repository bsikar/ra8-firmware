//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8P1 OSPI (xSPI0) and external SDRAM (SDRAMC) board bring-up validation.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const console_baud: u32 = 115_200;

pub export var g_ospi_sdram_ra8p1_mask: u32 = 0;
pub export var g_ospi_sdram_ra8p1_pass: u32 = 0;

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

    var status = board.rev1.Status{};
    const ospi_ok = board.rev1.initOspi(&status) == core.err.ok;
    const sdram_ok = board.rev1.initSdram(&status) == core.err.ok;

    var xspi_st: u32 = 0;
    const xspi_stat_ok = hal.abi.ra8_xspi_get_status(board.pins.Ospi.instance, &xspi_st) == core.err.ok;
    const budget_ok = board.workloads.validateBudget() == core.err.ok;

    var shram = board.shared_ram.SharedRam{};
    const shram_ok = (board.shared_ram.get(&shram) == core.err.ok) and (shram.size_bytes == 576 * 1024);

    @as(*volatile u32, &g_ospi_sdram_ra8p1_mask).* = status.initialized_mask;
    const mask_ok = (status.initialized_mask & (board.rev1.Mask.ospi | board.rev1.Mask.sdram)) ==
        (board.rev1.Mask.ospi | board.rev1.Mask.sdram);

    if (ospi_ok and sdram_ok and xspi_stat_ok and budget_ok and shram_ok and mask_ok) {
        @as(*volatile u32, &g_ospi_sdram_ra8p1_pass).* = 1;
        _ = board.leds.on(board.leds.led1);
        _ = board.console.write("ospi_sdram_ra8p1: ospi=PASS sdram=PASS\r\n");
    } else {
        _ = board.leds.on(board.leds.led2);
        _ = board.console.write("ospi_sdram_ra8p1: FAIL\r\n");
    }
    _ = board.console.flush();
    panicHalt();
}
