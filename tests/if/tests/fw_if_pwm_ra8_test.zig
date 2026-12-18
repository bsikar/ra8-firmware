//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Vectors for the RA8 GPT adapter behind the neutral PWM port.
//! Ported from `tests/if/src/test_fw_if_pwm_ra8.c`.

const std = @import("std");
const c = @import("core_if_test_compat");
const soc = @import("soc_ra8");

const k_test_ch: u32 = 7;
const k_test_ch_other: u32 = 3;
const k_test_ch_bit: u32 = 0x00000080;
const k_test_period: u32 = 999;
const k_test_period_long: u32 = 1999;
const k_test_half: u32 = 32768;
const k_test_quarter: u32 = 16384;
const k_test_half_cmp: u32 = 500;
const k_test_quarter_cmp: u32 = 250;
const k_test_full_cmp: u32 = 1000;
const k_test_long_cmp: u32 = 1000;
const k_test_ccr_a: usize = 0;
const k_test_ccr_c: usize = 2;
const k_test_gtior_a_mask: u32 = 0x000007FF;
const k_test_gtior_high: u32 = 0x00000109;
const k_test_gtior_low: u32 = 0x00000146;

fn pwmBound() !c.fw_pwm_t {
    var pwm = std.mem.zeroes(c.fw_pwm_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_ra8_bind(&pwm));
    return pwm;
}

fn outOf(index: u32) c.fw_pwm_ch_t {
    return .{ .index = @intCast(index) };
}

fn openHigh(pwm: *const c.fw_pwm_t, index: u32) !void {
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_pwm_open(pwm, outOf(index), k_test_period, c.k_fw_pwm_pol_active_high),
    );
}

test "caps: ten outputs, 32-bit, period_max one short, active-low" {
    const pwm = try pwmBound();
    var caps = std.mem.zeroes(c.fw_pwm_caps_t);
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
        c.fw_pwm_open(&pwm, outOf(c.k_fw_pwm_ra8_channel_count), k_test_period, c.k_fw_pwm_pol_active_high),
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
    try std.testing.expectEqual(k_test_period, reg.*.GTPR);
    try std.testing.expectEqual(k_test_gtior_high, reg.*.GTIOR & k_test_gtior_a_mask);
    try std.testing.expectEqual(@as(u32, 0), reg.*.GTCCR[k_test_ccr_a]);
    try std.testing.expectEqual(@as(u32, 0), reg.*.GTSTR);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_close(&pwm, outOf(k_test_ch)));
}

test "open active-low: inverted pattern, stop level high" {
    c.ra8_fake_mmap_reset();
    const pwm = try pwmBound();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_pwm_open(&pwm, outOf(k_test_ch_other), k_test_period, c.k_fw_pwm_pol_active_low),
    );
    try std.testing.expectEqual(
        k_test_gtior_low,
        soc.gpt.ra8_gpt(@intCast(k_test_ch_other)).?.GTIOR & k_test_gtior_a_mask,
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_close(&pwm, outOf(k_test_ch_other)));
}

test "duty while stopped lands in GTCCRA and its buffer; full never matches" {
    c.ra8_fake_mmap_reset();
    const pwm = try pwmBound();
    const reg = soc.gpt.ra8_gpt(@intCast(k_test_ch)).?;
    try openHigh(&pwm, k_test_ch);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_set_duty(&pwm, outOf(k_test_ch), k_test_half));
    try std.testing.expectEqual(k_test_half_cmp, reg.*.GTCCR[k_test_ccr_a]);
    try std.testing.expectEqual(k_test_half_cmp, reg.*.GTCCR[k_test_ccr_c]);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_set_duty(&pwm, outOf(k_test_ch), c.K_FW_PWM_DUTY_FULL));
    try std.testing.expectEqual(k_test_full_cmp, reg.*.GTCCR[k_test_ccr_a]);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_close(&pwm, outOf(k_test_ch)));
}

test "duty while running goes to the buffer only; start/stop hit ch 7" {
    c.ra8_fake_mmap_reset();
    const pwm = try pwmBound();
    const reg = soc.gpt.ra8_gpt(@intCast(k_test_ch)).?;
    try openHigh(&pwm, k_test_ch);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_start(&pwm, outOf(k_test_ch)));
    try std.testing.expectEqual(k_test_ch_bit, reg.*.GTSTR);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_set_duty(&pwm, outOf(k_test_ch), k_test_quarter));
    try std.testing.expectEqual(k_test_quarter_cmp, reg.*.GTCCR[k_test_ccr_c]);
    try std.testing.expectEqual(@as(u32, 0), reg.*.GTCCR[k_test_ccr_a]);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_stop(&pwm, outOf(k_test_ch)));
    try std.testing.expectEqual(k_test_ch_bit, reg.*.GTSTP);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_close(&pwm, outOf(k_test_ch)));
}

test "set_period keeps the duty ratio" {
    c.ra8_fake_mmap_reset();
    const pwm = try pwmBound();
    const reg = soc.gpt.ra8_gpt(@intCast(k_test_ch)).?;
    try openHigh(&pwm, k_test_ch);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_set_duty(&pwm, outOf(k_test_ch), k_test_half));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_set_period(&pwm, outOf(k_test_ch), k_test_period_long));
    try std.testing.expectEqual(k_test_period_long, reg.*.GTPR);
    try std.testing.expectEqual(k_test_long_cmp, reg.*.GTCCR[k_test_ccr_a]);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_close(&pwm, outOf(k_test_ch)));
}

test "double open busy; unopened refused; close frees for reopen" {
    c.ra8_fake_mmap_reset();
    const pwm = try pwmBound();
    try openHigh(&pwm, k_test_ch);
    try std.testing.expectEqual(
        c.k_ra8_err_busy,
        c.fw_pwm_open(&pwm, outOf(k_test_ch), k_test_period, c.k_fw_pwm_pol_active_low),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_pwm_start(&pwm, outOf(k_test_ch_other)));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_pwm_stop(&pwm, outOf(k_test_ch_other)));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_pwm_set_duty(&pwm, outOf(k_test_ch_other), 0));
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_state,
        c.fw_pwm_set_period(&pwm, outOf(k_test_ch_other), k_test_period),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_pwm_close(&pwm, outOf(k_test_ch_other)));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_close(&pwm, outOf(k_test_ch)));
    try openHigh(&pwm, k_test_ch);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_close(&pwm, outOf(k_test_ch)));
}

test "a channel held by one adapter is busy and closed to the other" {
    c.ra8_fake_mmap_reset();
    const pwm = try pwmBound();
    var tmr = std.mem.zeroes(c.fw_timer_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_ra8_bind(&tmr));
    const tch: c.fw_timer_ch_t = .{ .index = @intCast(k_test_ch) };

    try openHigh(&pwm, k_test_ch);
    try std.testing.expectEqual(
        c.k_ra8_err_busy,
        c.fw_timer_open(&tmr, tch, c.k_fw_timer_mode_free_run, k_test_period),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_timer_stop(&tmr, tch));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_timer_close(&tmr, tch));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_close(&pwm, outOf(k_test_ch)));

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_timer_open(&tmr, tch, c.k_fw_timer_mode_free_run, k_test_period),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_busy,
        c.fw_pwm_open(&pwm, outOf(k_test_ch), k_test_period, c.k_fw_pwm_pol_active_high),
    );
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_pwm_start(&pwm, outOf(k_test_ch)));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(&tmr, tch));
}
