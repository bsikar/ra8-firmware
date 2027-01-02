//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RA8P1 GPT channel 0 saw-wave PWM duty sweep and live counter check.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");

const gpt_channel: u8 = 0;
const gpt_mode_saw_pwm: u8 = 0;
const gpt_ps_div_4: u8 = 1;
const gpt_ccr_a: u8 = 0;
const pwm_period: u32 = 0x0000_FFFF;
const pwm_step: u32 = 1024;
const step_delay_ms: u32 = 10;

pub export var g_gpt_pwm_ra8p1_match: u32 = 0;
pub export var g_gpt_pwm_ra8p1_err: u32 = 0;

fn panicHalt() noreturn {
    while (true) {
        asm volatile ("wfi");
    }
}

pub fn main() void {
    const bcfg = board.bringup.Cfg{
        .console_baud = 0,
        .leds_mask = board.bringup.Leds.led1,
        .enable_interrupts = false,
    };
    var rates = board.bringup.Rates{};
    if (board.bringup.run(&bcfg, &rates) != core.err.ok) {
        @as(*volatile u32, &g_gpt_pwm_ra8p1_err).* += 1;
        panicHalt();
    }
    if (core.time.init(rates.cpuclk0_hz) != core.err.ok) {
        @as(*volatile u32, &g_gpt_pwm_ra8p1_err).* += 1;
        panicHalt();
    }
    hal.isr.enableGlobals();

    const cfg = hal.gpt.Cfg{
        .mode = gpt_mode_saw_pwm,
        .prescaler = gpt_ps_div_4,
        .period = pwm_period,
        .duty_a = 0,
        .duty_b = 0,
        .auto_start = true,
    };
    if (hal.abi.ra8_gpt_init(gpt_channel, &cfg) != core.err.ok) {
        @as(*volatile u32, &g_gpt_pwm_ra8p1_err).* += 1;
        panicHalt();
    }

    var duty: u32 = 0;
    var up = true;
    var prev_count: u32 = 0;
    var have_prev = false;

    while (true) {
        if (hal.abi.ra8_gpt_set_duty(gpt_channel, gpt_ccr_a, duty) != core.err.ok) {
            @as(*volatile u32, &g_gpt_pwm_ra8p1_err).* += 1;
            break;
        }
        var now_count: u32 = 0;
        if (hal.abi.ra8_gpt_read(gpt_channel, &now_count) != core.err.ok) {
            @as(*volatile u32, &g_gpt_pwm_ra8p1_err).* += 1;
        } else if (have_prev and now_count == prev_count) {
            @as(*volatile u32, &g_gpt_pwm_ra8p1_err).* += 1;
            prev_count = now_count;
        } else {
            @as(*volatile u32, &g_gpt_pwm_ra8p1_match).* += 1;
            prev_count = now_count;
            have_prev = true;
        }
        if (up) {
            if (duty + pwm_step >= pwm_period) {
                duty = pwm_period;
                up = false;
            } else {
                duty += pwm_step;
            }
        } else {
            if (duty <= pwm_step) {
                duty = 0;
                up = true;
            } else {
                duty -= pwm_step;
            }
        }
        _ = board.leds.toggle(board.leds.led1);
        core.time.delayMs(step_delay_ms);
    }
    panicHalt();
}
