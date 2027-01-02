//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! SW1 -> LED1 mirror demo for the EK-RA8D2 (hw_validated HIL).

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;
const ra8_board_led1: u8 = 0;
const ra8_board_sw1: u8 = 0;
const ra8_board_sw_released: u8 = 0;
const ra8_board_sw_pressed: u8 = 1;
const ra8_board_bringup_led1: u32 = 1;
const gpio_demo_poll_ms: u32 = 100;

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

/// HIL liveness counter -- read externally by scripts/hil/jlink_memprobe.sh.
export var g_gpio_input_tick: u32 = 0;
export var g_gpio_input_err: u32 = 0;
export var g_gpio_input_last_state: u32 = 0;

fn panicHalt() noreturn {
    const err_ptr: *volatile u32 = &g_gpio_input_err;
    err_ptr.* +%= 1;
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const cfg = BringupCfg{ .leds_mask = ra8_board_bringup_led1 };
    var out = BringupOut{};
    if (board.bringup.run(&cfg, &out) != ok) panicHalt();
    if (board.switches.init(ra8_board_sw1) != ok) panicHalt();
}

fn oneIter(out_state: *u8) u16 {
    const err = board.switches.read(ra8_board_sw1, out_state);
    if (err != ok) return err;
    if (out_state.* != ra8_board_sw_released and out_state.* != ra8_board_sw_pressed) {
        return core.err.invalid_state;
    }
    const st_ptr: *volatile u32 = &g_gpio_input_last_state;
    st_ptr.* = out_state.*;
    if (out_state.* == ra8_board_sw_pressed) {
        return board.leds.on(ra8_board_led1);
    }
    return board.leds.off(ra8_board_led1);
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    while (true) {
        var s: u8 = ra8_board_sw_released;
        if (oneIter(&s) != ok) break;
        const tick_ptr: *volatile u32 = &g_gpio_input_tick;
        tick_ptr.* += 1;
        core.time.delayMs(gpio_demo_poll_ms);
    }
    panicHalt();
}
