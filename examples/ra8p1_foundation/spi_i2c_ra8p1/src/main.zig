//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8P1 SPI_B0 internal-loopback verification and IIC1 controller bring-up.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const console_baud: u32 = 115_200;
const spi_baud_hz: u32 = 1_000_000;
const i2c_baud_hz: u32 = 100_000;
const pattern_len: u8 = 16;
const pattern_base: u8 = 0xA0;

const SpiCfg = extern struct {
    baud_hz: u32 = 0,
    pclka_hz: u32 = 0,
    mode: u8 = 0,
    lsb_first: bool = false,
    loopback: bool = false,
};

pub export var g_spi_i2c_ra8p1_pass: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

fn verifySpiLoopback() bool {
    var i: u8 = 0;
    while (i < pattern_len) : (i += 1) {
        const tx = pattern_base +% i;
        var rx: u8 = 0;
        if (hal.abi.ra8_spi_xfer8(board.pins.Spi.channel, tx, &rx) != core.err.ok) return false;
        if (rx != tx) return false;
    }
    return true;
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
    if (board.pins.spiInit() != core.err.ok) panicHalt();
    if (board.pins.i2cInit() != core.err.ok) panicHalt();

    const spi_cfg = SpiCfg{
        .baud_hz = spi_baud_hz,
        .pclka_hz = rates.pclka_hz,
        .mode = 0,
        .lsb_first = false,
        .loopback = true,
    };
    const spi_init_ok = hal.abi.ra8_spi_init(board.pins.Spi.channel, &spi_cfg) == core.err.ok;
    const spi_ok = spi_init_ok and verifySpiLoopback();

    var pclkb_hz: u32 = board.clock.StandardRates.pclkb_hz;
    _ = board.clock.getHz(board.vocab.ClockId.pclkb, &pclkb_hz);
    const i2c_cfg = hal.i2c.Cfg{
        .bus_hz = i2c_baud_hz,
        .pclkb_hz = if (pclkb_hz != 0) pclkb_hz else board.clock.StandardRates.pclkb_hz,
    };
    const i2c_ok = hal.abi.ra8_i2c_init(board.pins.I2c.channel, &i2c_cfg) == core.err.ok;

    hal.isr.enableGlobals();
    if (spi_ok and i2c_ok) {
        @as(*volatile u32, &g_spi_i2c_ra8p1_pass).* = 1;
        _ = board.leds.on(board.leds.led1);
        _ = board.console.write("spi_i2c_ra8p1: spi_loop=PASS i2c_init=PASS\r\n");
    } else {
        _ = board.leds.on(board.leds.led2);
        _ = board.console.write("spi_i2c_ra8p1: FAIL\r\n");
    }
    _ = board.console.flush();
    panicHalt();
}
