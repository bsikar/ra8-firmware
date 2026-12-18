// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: GPT PWM duty-cycle LED demo.
//! Mirrors examples/ek_ra8d2/hw_validated/hil/gpt_pwm_demo/src/main.c bring-up.

const std = @import("std");
const c = @import("mocks_part1_compat");

const k_test_gpt_pwm_period: u32 = 0x0000_FFFF;
const k_test_gpt_pwm_step_pct: u32 = 1024;
const k_test_gpt_pwm_mid_duty: u32 = 0x0000_A000;
const k_test_gpt_pwm_channel: u8 = 0;
const k_test_gpt_pwm_channel_bad: u8 = 99;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
}

fn makeCfg() c.ra8_gpt_cfg_t {
    var cfg = std.mem.zeroes(c.ra8_gpt_cfg_t);
    cfg.mode = c.k_ra8_gpt_mode_saw_pwm;
    cfg.prescaler = c.k_ra8_gpt_ps_div_4;
    cfg.period = k_test_gpt_pwm_period;
    cfg.duty_a = 0;
    cfg.duty_b = 0;
    cfg.auto_start = true;
    return cfg;
}

// Golden bring-up: configure + drive a duty value.
// MC/DC: Decision in app `ra8_gpt_init != ok`.
test "gpt_pwm_demo: arm + duty sweep" {
    _ = k_test_gpt_pwm_step_pct;
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_init(k_test_gpt_pwm_channel, &cfg));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_gpt_set_duty(k_test_gpt_pwm_channel, c.k_ra8_gpt_ccr_a, k_test_gpt_pwm_mid_duty),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_stop(k_test_gpt_pwm_channel));
}

// NULL cfg rejected by `ra8_gpt_init`.
test "gpt_pwm_demo: NULL cfg rejected" {
    resetWorld();
    try std.testing.expect(c.ra8_gpt_init(k_test_gpt_pwm_channel, null) != c.k_ra8_ok);
}

// Bad channel rejected by `ra8_gpt_init`.
test "gpt_pwm_demo: bad channel rejected" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expect(c.ra8_gpt_init(k_test_gpt_pwm_channel_bad, &cfg) != c.k_ra8_ok);
}
