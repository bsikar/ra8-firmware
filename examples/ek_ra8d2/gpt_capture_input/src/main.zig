//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GPT input-capture-style demo: measure SW1 press period on EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const ok: u16 = 0;
const ra8_board_led1: u8 = 0;
const ra8_board_sw1: u8 = 0;
const ra8_board_sw_released: u8 = 0;
const ra8_board_sw_pressed: u8 = 1;
const ra8_board_bringup_led1: u32 = 1;
const ra8_gpt_mode_saw_pwm: u8 = 0;
const ra8_gpt_ps_div_64: u8 = 3;

const gpt_capture_period: u32 = 0xFFFF_FFFF;
const gpt_capture_poll_period_ms: u32 = 10;
const gpt_capture_channel: u8 = 0;

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

const GptCfg = hal.gpt.Cfg;

/// HIL liveness counter -- incremented when GTCNT advances between samples.
export var g_gpt_capture_tick: u32 = 0;
export var g_gpt_capture_err: u32 = 0;
export var g_gpt_capture_last_delta: u32 = 0;

fn recordErr() void {
    const err_ptr: *volatile u32 = &g_gpt_capture_err;
    err_ptr.* +%= 1;
}

fn panicHalt() noreturn {
    recordErr();
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{ .leds_mask = ra8_board_bringup_led1 };
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != ok) panicHalt();
    if (board.switches.init(ra8_board_sw1) != ok) panicHalt();
    const cfg = GptCfg{
        .mode = ra8_gpt_mode_saw_pwm,
        .prescaler = ra8_gpt_ps_div_64,
        .period = gpt_capture_period,
        .duty_a = 0,
        .duty_b = 0,
        .auto_start = true,
    };
    if (hal.abi.ra8_gpt_init(gpt_capture_channel, &cfg) != ok) panicHalt();
}

fn readCounter(out_val: *u32) u16 {
    return hal.abi.ra8_gpt_read(gpt_capture_channel, out_val);
}

fn detectEdge(prev: *u8, out_fell: *bool) u16 {
    var now: u8 = ra8_board_sw_released;
    const err = board.switches.read(ra8_board_sw1, &now);
    if (err != ok) return err;
    out_fell.* = (prev.* == ra8_board_sw_released) and (now == ra8_board_sw_pressed);
    prev.* = now;
    return ok;
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    var last_state: u8 = ra8_board_sw_released;
    var last_tick: u32 = 0;
    var prev_count: u32 = 0;
    var have_prev = false;

    while (true) {
        var fell = false;
        if (detectEdge(&last_state, &fell) != ok) {
            recordErr();
        } else if (fell) {
            var now: u32 = 0;
            if (readCounter(&now) != ok) {
                recordErr();
            } else {
                const delta_ptr: *volatile u32 = &g_gpt_capture_last_delta;
                delta_ptr.* = now -% last_tick;
                last_tick = now;
                if (board.leds.toggle(ra8_board_led1) != ok) recordErr();
            }
        }
        var now_count: u32 = 0;
        if (readCounter(&now_count) != ok) {
            recordErr();
        } else {
            if (have_prev) {
                if (now_count != prev_count) {
                    const delta_ptr: *volatile u32 = &g_gpt_capture_last_delta;
                    delta_ptr.* = now_count -% prev_count;
                    const tick_ptr: *volatile u32 = &g_gpt_capture_tick;
                    tick_ptr.* += 1;
                } else {
                    recordErr();
                }
            }
            prev_count = now_count;
            have_prev = true;
        }
        core.time.delayMs(gpt_capture_poll_period_ms);
    }
}
