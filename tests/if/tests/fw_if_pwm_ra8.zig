//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Vectors for the RA8 GPT adapter behind the neutral PWM port.

const std = @import("std");
const c = @import("core_if_api");
const soc = @import("ra8_regs");

const k_test_ch: u32 = 7;
const test_ch_other: u32 = 3;
const test_ch_bit: u32 = 0x00000080;
const test_period: u32 = 999;
const test_period_long: u32 = 1999;
const test_half: u32 = 32768;
const test_quarter: u32 = 16384;
const test_half_cmp: u32 = 500;
const test_quarter_cmp: u32 = 250;
const test_full_cmp: u32 = 1000;
const test_long_cmp: u32 = 1000;
const test_ccr_a: usize = 0;
const test_ccr_c: usize = 2;
const test_gtior_a_mask: u32 = 0x000007FF;
const test_gtior_high: u32 = 0x00000109;
const test_gtior_low: u32 = 0x00000146;

fn pwmBound() !c.FwPwm {
    var pwm: c.FwPwm = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_ra8_bind(&pwm));
    return pwm;
}

fn outOf(index: u32) c.FwPwmCh {
    return .{ .index = @intCast(index) };
}

fn openHigh(pwm: *const c.FwPwm, index: u32) !void {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_pwm_open(pwm, outOf(index), test_period, c.k_fw_pwm_pol_active_high),
    );
}

test "caps: ten outputs, 32-bit, period_max one short, active-low" {
    const pwm = try pwmBound();
    var caps: c.FwPwmCaps = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_get_caps(&pwm, &caps));
    try std.testing.expectEqual(@as(u8, c.k_fw_pwm_ra8_channel_count), caps.channel_count);
    try std.testing.expectEqual(@as(u8, c.k_fw_pwm_ra8_counter_bits), caps.counter_bits);
    try std.testing.expectEqual(std.math.maxInt(u32) - 1, caps.period_max);
    try std.testing.expect(caps.has_active_low);
}

test "output 10 not found; a full 32-bit period is out of range" {
    const pwm = try pwmBound();
    try std.testing.expectEqual(
        c.k_ra8_err_not_found,
        c.fw_pwm_open(&pwm, outOf(c.k_fw_pwm_ra8_channel_count), test_period, c.k_fw_pwm_pol_active_high),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_out_of_range,
        c.fw_pwm_open(&pwm, outOf(k_test_ch), std.math.maxInt(u32), c.k_fw_pwm_pol_active_high),
    );
}

test "open active-high: GTPR, pin A on, stop low, duty zero, stopped" {
    c.ra8_fake_mmap_reset();
    const pwm = try pwmBound();
    const reg = soc.gpt.ra8_gpt(@intCast(k_test_ch)).?;
    try openHigh(&pwm, k_test_ch);
    try std.testing.expectEqual(test_period, reg.*.GTPR);
    try std.testing.expectEqual(test_gtior_high, reg.*.GTIOR & test_gtior_a_mask);
    try std.testing.expectEqual(@as(u32, 0), reg.*.GTCCR[test_ccr_a]);
    try std.testing.expectEqual(@as(u32, 0), reg.*.GTSTR);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_close(&pwm, outOf(k_test_ch)));
}

test "open active-low: inverted pattern, stop level high" {
    c.ra8_fake_mmap_reset();
    const pwm = try pwmBound();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_pwm_open(&pwm, outOf(test_ch_other), test_period, c.k_fw_pwm_pol_active_low),
    );
    try std.testing.expectEqual(
        test_gtior_low,
        soc.gpt.ra8_gpt(@intCast(test_ch_other)).?.GTIOR & test_gtior_a_mask,
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_close(&pwm, outOf(test_ch_other)));
}

test "duty while stopped lands in GTCCRA and its buffer; full never matches" {
    c.ra8_fake_mmap_reset();
    const pwm = try pwmBound();
    const reg = soc.gpt.ra8_gpt(@intCast(k_test_ch)).?;
    try openHigh(&pwm, k_test_ch);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_set_duty(&pwm, outOf(k_test_ch), test_half));
    try std.testing.expectEqual(test_half_cmp, reg.*.GTCCR[test_ccr_a]);
    try std.testing.expectEqual(test_half_cmp, reg.*.GTCCR[test_ccr_c]);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_set_duty(&pwm, outOf(k_test_ch), c.K_FW_PWM_DUTY_FULL));
    try std.testing.expectEqual(test_full_cmp, reg.*.GTCCR[test_ccr_a]);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_close(&pwm, outOf(k_test_ch)));
}

test "duty while running goes to the buffer only; start/stop hit ch 7" {
    c.ra8_fake_mmap_reset();
    const pwm = try pwmBound();
    const reg = soc.gpt.ra8_gpt(@intCast(k_test_ch)).?;
    try openHigh(&pwm, k_test_ch);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_start(&pwm, outOf(k_test_ch)));
    try std.testing.expectEqual(test_ch_bit, reg.*.GTSTR);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_set_duty(&pwm, outOf(k_test_ch), test_quarter));
    try std.testing.expectEqual(test_quarter_cmp, reg.*.GTCCR[test_ccr_c]);
    try std.testing.expectEqual(@as(u32, 0), reg.*.GTCCR[test_ccr_a]);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_stop(&pwm, outOf(k_test_ch)));
    try std.testing.expectEqual(test_ch_bit, reg.*.GTSTP);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_close(&pwm, outOf(k_test_ch)));
}

test "set_period keeps the duty ratio" {
    c.ra8_fake_mmap_reset();
    const pwm = try pwmBound();
    const reg = soc.gpt.ra8_gpt(@intCast(k_test_ch)).?;
    try openHigh(&pwm, k_test_ch);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_set_duty(&pwm, outOf(k_test_ch), test_half));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_set_period(&pwm, outOf(k_test_ch), test_period_long));
    try std.testing.expectEqual(test_period_long, reg.*.GTPR);
    try std.testing.expectEqual(test_long_cmp, reg.*.GTCCR[test_ccr_a]);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_close(&pwm, outOf(k_test_ch)));
}

test "double open busy; unopened refused; close frees for reopen" {
    c.ra8_fake_mmap_reset();
    const pwm = try pwmBound();
    try openHigh(&pwm, k_test_ch);
    try std.testing.expectEqual(
        c.k_ra8_err_busy,
        c.fw_pwm_open(&pwm, outOf(k_test_ch), test_period, c.k_fw_pwm_pol_active_low),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_pwm_start(&pwm, outOf(test_ch_other)));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_pwm_stop(&pwm, outOf(test_ch_other)));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_pwm_set_duty(&pwm, outOf(test_ch_other), 0));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.fw_pwm_set_period(&pwm, outOf(test_ch_other), test_period),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_pwm_close(&pwm, outOf(test_ch_other)));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_close(&pwm, outOf(k_test_ch)));
    try openHigh(&pwm, k_test_ch);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_close(&pwm, outOf(k_test_ch)));
}

test "a channel held by one adapter is busy and closed to the other" {
    c.ra8_fake_mmap_reset();
    const pwm = try pwmBound();
    var tmr: c.FwTimer = .{};
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_ra8_bind(&tmr));
    const tch: c.FwTimerCh = .{ .index = @intCast(k_test_ch) };

    try openHigh(&pwm, k_test_ch);
    try std.testing.expectEqual(
        c.k_ra8_err_busy,
        c.fw_timer_open(&tmr, tch, c.k_fw_timer_mode_free_run, test_period),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_timer_stop(&tmr, tch));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_timer_close(&tmr, tch));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_close(&pwm, outOf(k_test_ch)));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_timer_open(&tmr, tch, c.k_fw_timer_mode_free_run, test_period),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_busy,
        c.fw_pwm_open(&pwm, outOf(k_test_ch), test_period, c.k_fw_pwm_pol_active_high),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_pwm_start(&pwm, outOf(k_test_ch)));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(&tmr, tch));
}
