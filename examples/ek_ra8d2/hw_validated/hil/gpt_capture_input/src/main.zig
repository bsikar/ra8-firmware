//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GPT input-capture-style demo: measure SW1 press period on EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_ok: u16 = 0;
const k_ra8_board_led1: u8 = 0;
const k_ra8_board_sw1: u8 = 0;
const k_ra8_board_sw_released: u8 = 0;
const k_ra8_board_sw_pressed: u8 = 1;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_gpt_mode_saw_pwm: u8 = 0;
const k_ra8_gpt_ps_div_64: u8 = 3;

const k_gpt_capture_period: u32 = 0xFFFF_FFFF;
const k_gpt_capture_poll_period_ms: u32 = 10;
const k_gpt_capture_channel: u8 = 0;

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

const GptCfg = hal.gpt.Cfg;

/// HIL liveness counter -- incremented when GTCNT advances between samples.
export var g_gpt_capture_tick: u32 = 0;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{ .leds_mask = k_ra8_board_bringup_led1 };
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
    if (board.switches.init(k_ra8_board_sw1) != k_ra8_ok) panicHalt();
    const cfg = GptCfg{
        .mode = k_ra8_gpt_mode_saw_pwm,
        .prescaler = k_ra8_gpt_ps_div_64,
        .period = k_gpt_capture_period,
        .duty_a = 0,
        .duty_b = 0,
        .auto_start = true,
    };
    if (hal.abi.ra8_gpt_init(k_gpt_capture_channel, &cfg) != k_ra8_ok) panicHalt();
}

fn readCounter() u32 {
    var val: u32 = 0;
    if (hal.abi.ra8_gpt_read(k_gpt_capture_channel, &val) != k_ra8_ok) {
        return 0xFFFF_FFFF;
    }
    return val;
}

fn detectEdge(prev: *u8) bool {
    var now: u8 = k_ra8_board_sw_released;
    if (board.switches.read(k_ra8_board_sw1, &now) != k_ra8_ok) return false;
    const fell = (prev.* == k_ra8_board_sw_released) and (now == k_ra8_board_sw_pressed);
    prev.* = now;
    return fell;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    var last_state: u8 = k_ra8_board_sw_released;
    var last_tick: u32 = 0;
    var prev_count: u32 = 0;
    var have_prev = false;

    while (true) {
        if (detectEdge(&last_state)) {
            const now = readCounter();
            _ = now -% last_tick;
            last_tick = now;
            _ = board.leds.toggle(k_ra8_board_led1);
        }
        const now_count = readCounter();
        if (now_count != 0xFFFF_FFFF) {
            if (have_prev and (now_count != prev_count)) {
                const tick_ptr: *volatile u32 = &g_gpt_capture_tick;
                tick_ptr.* += 1;
            }
            prev_count = now_count;
            have_prev = true;
        }
        core.time.delayMs(k_gpt_capture_poll_period_ms);
    }
}
