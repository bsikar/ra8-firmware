//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! FPB-RA8E1 SPI_B0 hardware internal-loopback verification via `ra8_hal`.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = core.err.ok;
const console_baud: u32 = 115_200;
const spi_channel: u8 = 0;
const spi_baud_hz: u32 = 1_000_000;
const pattern_len: u8 = 16;
const pattern_base: u8 = 0xA0;

export var g_spi_pass: u32 = 0;
export var g_spi_fail: u32 = 0;

fn failHalt(msg: []const u8) noreturn {
    const fp: *volatile u32 = &g_spi_fail;
    fp.* +%= 1;
    _ = board.console.write(msg);
    while (true) asm volatile ("wfi");
}

pub fn main() void {
    const bcfg: board.bringup.Cfg = .{
        .console_baud = console_baud,
        .leds_mask = board.bringup.Leds.all,
    };
    var rates: board.bringup.Rates = .{};
    if (board.bringup.run(&bcfg, &rates) != ok) failHalt("spi_loopback_fpb_ra8e1: FAIL bringup\r\n");
    hal.isr.enableGlobals();

    const spi_cfg: hal.spi.Cfg = .{
        .baud_hz = spi_baud_hz,
        .pclka_hz = rates.pclka_hz,
        .mode = 0,
        .lsb_first = false,
        .loopback = true,
    };
    if (hal.abi.ra8_spi_init(spi_channel, &spi_cfg) != ok) {
        failHalt("spi_loopback_fpb_ra8e1: FAIL init\r\n");
    }

    var i: u8 = 0;
    while (i < pattern_len) : (i += 1) {
        const tx: u8 = pattern_base +% i;
        var rx: u8 = 0;
        if (hal.abi.ra8_spi_xfer8(spi_channel, tx, &rx) != ok) {
            failHalt("spi_loopback_fpb_ra8e1: FAIL xfer\r\n");
        }
        if (rx != tx) failHalt("spi_loopback_fpb_ra8e1: FAIL mismatch\r\n");
    }

    if (hal.abi.ra8_spi_deinit(spi_channel) != ok) {
        failHalt("spi_loopback_fpb_ra8e1: FAIL deinit\r\n");
    }

    const pp: *volatile u32 = &g_spi_pass;
    pp.* +%= 1;
    _ = board.leds.toggle(board.leds.led1);
    _ = board.console.write("spi_loopback_fpb_ra8e1: PASS\r\n");

    while (true) {
        _ = board.leds.toggle(board.leds.led1);
        core.time.delayMs(200);
    }
}
