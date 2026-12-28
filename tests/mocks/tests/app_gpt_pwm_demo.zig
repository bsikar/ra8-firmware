// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: GPT PWM duty-cycle LED demo.
//! Mirrors examples/ek_ra8d2/gpt_pwm_demo/src/main bring-up.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const defs = @import("mock_test_defs.zig");

const test_gpt_pwm_period: u32 = 0x0000_FFFF;
const test_gpt_pwm_step_pct: u32 = 1024;
const test_gpt_pwm_mid_duty: u32 = 0x0000_A000;
const test_gpt_pwm_channel: u8 = 0;
const test_gpt_pwm_channel_bad: u8 = 99;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
}

fn makeCfg() defs.Ra8GptCfg {
    var cfg: defs.Ra8GptCfg = .{ .mode = 0, .prescaler = 0, .period = 0, .duty_a = 0, .duty_b = 0, .auto_start = false };
    cfg.mode = defs.ra8_gpt_mode_saw_pwm;
    cfg.prescaler = defs.ra8_gpt_ps_div_4;
    cfg.period = test_gpt_pwm_period;
    cfg.duty_a = 0;
    cfg.duty_b = 0;
    cfg.auto_start = true;
    return cfg;
}

// Golden bring-up: configure + drive a duty value.
// MC/DC: Decision in app `ra8_gpt_init != ok`.
test "gpt_pwm_demo: arm + duty sweep" {
    _ = test_gpt_pwm_step_pct;
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_gpt_init(test_gpt_pwm_channel, &cfg));
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_gpt_set_duty(test_gpt_pwm_channel, defs.ra8_gpt_ccr_a, test_gpt_pwm_mid_duty),
    );
    try std.testing.expectEqual(err.ok, hal.abi.ra8_gpt_stop(test_gpt_pwm_channel));
}

// NULL cfg rejected by `ra8_gpt_init`.
test "gpt_pwm_demo: NULL cfg rejected" {
    resetWorld();
    try std.testing.expect(hal.abi.ra8_gpt_init(test_gpt_pwm_channel, null) != err.ok);
}

// Bad channel rejected by `ra8_gpt_init`.
test "gpt_pwm_demo: bad channel rejected" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expect(hal.abi.ra8_gpt_init(test_gpt_pwm_channel_bad, &cfg) != err.ok);
}
