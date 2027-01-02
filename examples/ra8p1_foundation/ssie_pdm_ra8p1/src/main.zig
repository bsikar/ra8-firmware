//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8P1 SSIE0 I2S playback setup and PDM-IF microphone controller bring-up.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const console_baud: u32 = 115_200;

const sine_block = [_]i16{
    0,       12_539,  23_170,  30_273,
    32_767,  30_273,  23_170,  12_539,
    0,       -12_539, -23_170, -30_273,
    -32_767, -30_273, -23_170, -12_539,
};

pub export var g_ssie_pdm_ra8p1_pass: u32 = 0;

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

    const ssie_ok = (board.audio.init(48_000, 16, 2) == core.err.ok) and
        (board.audio.playSampleBlock(&sine_block) == core.err.ok) and
        (hal.abi.ra8_ssie_stop(board.pins.Audio.ssie_channel) == core.err.ok) and
        (hal.abi.ra8_ssie_deinit(board.pins.Audio.ssie_channel) == core.err.ok);

    const pdm_cfg = hal.pdm.Config{
        .sinc_order = 2,
        .clock_div = 1,
        .sinc_dec = 64,
        .rx_threshold = 4,
    };
    const pdm_ok = (board.audio.pdmRoute() == core.err.ok) and
        (hal.abi.ra8_pdm_init() == core.err.ok) and
        (hal.abi.ra8_pdm_configure(board.pins.Audio.pdm_channel, &pdm_cfg) == core.err.ok) and
        (hal.abi.ra8_pdm_deinit() == core.err.ok);

    if (ssie_ok and pdm_ok) {
        @as(*volatile u32, &g_ssie_pdm_ra8p1_pass).* = 1;
        _ = board.leds.on(board.leds.led1);
        _ = board.console.write("ssie_pdm_ra8p1: ssie=PASS pdm=PASS\r\n");
    } else {
        _ = board.leds.on(board.leds.led2);
        _ = board.console.write("ssie_pdm_ra8p1: FAIL\r\n");
    }
    _ = board.console.flush();
    panicHalt();
}
