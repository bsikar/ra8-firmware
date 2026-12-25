//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! SW1 -> LED1 mirror demo for the EK-RA8D2 (hw_validated HIL).

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_sw1: u8 = 0;
const k_ra8_board_sw_released: u8 = 0;
const k_ra8_board_sw_pressed: u8 = 1;
const k_ra8_board_bringup_led1: u32 = 1;
const k_gpio_demo_poll_ms: u32 = 100;

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

/// HIL liveness counter -- read externally by scripts/hil/jlink_memprobe.sh.
export var g_gpio_input_tick: u32 = 0;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const cfg = BringupCfg{ .leds_mask = k_ra8_board_bringup_led1 };
    var out = BringupOut{};
    if (board.bringup.run(&cfg, &out) != k_ra8_ok) panicHalt();
    if (board.switches.init(k_ra8_board_sw1) != k_ra8_ok) panicHalt();
}

fn oneIter(out_state: *u8) u16 {
    const err = board.switches.read(k_ra8_board_sw1, out_state);
    if (err != k_ra8_ok) return err;
    if (out_state.* == k_ra8_board_sw_pressed) {
        return board.leds.on(k_ra8_board_led1);
    }
    return board.leds.off(k_ra8_board_led1);
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    while (true) {
        var s: u8 = k_ra8_board_sw_released;
        if (oneIter(&s) != k_ra8_ok) break;
        const tick_ptr: *volatile u32 = &g_gpio_input_tick;
        tick_ptr.* += 1;
        core.time.delayMs(k_gpio_demo_poll_ms);
    }
    panicHalt();
}
