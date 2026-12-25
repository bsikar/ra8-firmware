//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GPT PWM duty-cycle LED demo for EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const k_ra8_ok: u16 = 0;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_gpt_mode_saw_pwm: u8 = 0;
const k_ra8_gpt_ps_div_4: u8 = 1;
const k_ra8_gpt_ccr_a: u8 = 0;

const k_gpt_pwm_demo_period: u32 = 0x0000_FFFF;
const k_gpt_pwm_demo_step_ms: u32 = 20;
const k_gpt_pwm_demo_step_pct: u32 = 1024;
const k_gpt_pwm_demo_channel: u8 = 0;

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

const GptCfg = hal.gpt.Cfg;

export var g_gpt_pwm_match: u32 = 0;
export var g_gpt_pwm_mismatch: u32 = 0;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{ .leds_mask = k_ra8_board_bringup_led1 };
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
}

fn arm() u16 {
    const cfg = GptCfg{
        .mode = k_ra8_gpt_mode_saw_pwm,
        .prescaler = k_ra8_gpt_ps_div_4,
        .period = k_gpt_pwm_demo_period,
        .duty_a = 0,
        .duty_b = 0,
        .auto_start = true,
    };
    return hal.abi.ra8_gpt_init(k_gpt_pwm_demo_channel, &cfg);
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();

    if (arm() != k_ra8_ok) panicHalt();

    var duty: u32 = 0;
    var up = true;
    var prev_count: u32 = 0;
    var have_prev = false;

    while (true) {
        if (hal.abi.ra8_gpt_set_duty(k_gpt_pwm_demo_channel, k_ra8_gpt_ccr_a, duty) != k_ra8_ok) {
            const mp: *volatile u32 = &g_gpt_pwm_mismatch;
            mp.* += 1;
            break;
        }
        var now_count: u32 = 0;
        if (hal.abi.ra8_gpt_read(k_gpt_pwm_demo_channel, &now_count) != k_ra8_ok) {
            const mp: *volatile u32 = &g_gpt_pwm_mismatch;
            mp.* += 1;
        } else if (have_prev and (now_count == prev_count)) {
            const mp: *volatile u32 = &g_gpt_pwm_mismatch;
            mp.* += 1;
            prev_count = now_count;
        } else {
            const p: *volatile u32 = &g_gpt_pwm_match;
            p.* += 1;
            prev_count = now_count;
            have_prev = true;
        }
        if (up) {
            if (duty + k_gpt_pwm_demo_step_pct >= k_gpt_pwm_demo_period) {
                duty = k_gpt_pwm_demo_period;
                up = false;
            } else {
                duty += k_gpt_pwm_demo_step_pct;
            }
        } else {
            if (duty <= k_gpt_pwm_demo_step_pct) {
                duty = 0;
                up = true;
            } else {
                duty -= k_gpt_pwm_demo_step_pct;
            }
        }
        core.time.delayMs(k_gpt_pwm_demo_step_ms);
    }
    panicHalt();
}
