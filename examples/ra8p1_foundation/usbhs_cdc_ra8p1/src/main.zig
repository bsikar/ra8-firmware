//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8P1 USBHS peripheral device bring-up and bare-metal CDC-ACM line coding check.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const console_baud: u32 = 115_200;

const CdcLineCoding = extern struct {
    dte_rate: u32 = 0,
    char_format: u8 = 0,
    parity_type: u8 = 0,
    data_bits: u8 = 0,
};

pub export var g_usbhs_cdc_ra8p1_baud: u32 = 0;
pub export var g_usbhs_cdc_ra8p1_pass: u32 = 0;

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

    const usb_ok = board.usb.portInit(board.usb.Port.hs, board.usb.Role.device) == core.err.ok;
    const cdc_init_ok = hal.abi.ra8_usb_cdc_init(board.vocab.Usb.speed_hs) == core.err.ok;
    var lc = CdcLineCoding{};
    const lc_ok = (hal.abi.ra8_usb_cdc_get_line_coding(&lc) == core.err.ok) and (lc.dte_rate > 0);
    @as(*volatile u32, &g_usbhs_cdc_ra8p1_baud).* = lc.dte_rate;

    if (usb_ok and cdc_init_ok and lc_ok) {
        @as(*volatile u32, &g_usbhs_cdc_ra8p1_pass).* = 1;
        _ = board.leds.on(board.leds.led1);
        _ = board.console.write("usbhs_cdc_ra8p1: usbhs=PASS cdc=PASS\r\n");
    } else {
        _ = board.leds.on(board.leds.led2);
        _ = board.console.write("usbhs_cdc_ra8p1: FAIL\r\n");
    }
    _ = board.console.flush();
    panicHalt();
}
