//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Vectors for the RA8 GPT adapter behind the neutral PWM port.

const std = @import("std");
const err_mod = @import("fw_core").err;
const fw_if = @import("fw_if_api");
const fw_pwm = fw_if.pwm;
const fw_timer = fw_if.timer;
const if_ra8_gpt = @import("if_ra8_gpt");
const mocks = @import("ra8_test_mocks");

const fw_pwm_ra8_channel_count: u32 = 10;
const fw_pwm_ra8_counter_bits: u32 = 32;
const soc = @import("ra8_regs");

const test_ch: u32 = 7;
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

fn pwmBound() !fw_pwm.Pwm {
    var pwm: fw_pwm.Pwm = .{};
    try std.testing.expectEqual(err_mod.ok, if_ra8_gpt.abi.fw_pwm_ra8_bind(&pwm));
    return pwm;
}

fn outOf(index: u32) fw_pwm.Ch {
    return .{ .index = @intCast(index) };
}

fn openHigh(pwm: *const fw_pwm.Pwm, index: u32) !void {
    try std.testing.expectEqual(
        err_mod.ok,
        fw_pwm.open(pwm, outOf(index), test_period, fw_pwm.Polarity.active_high),
    );
}

test "caps: ten outputs, 32-bit, period_max one short, active-low" {
    const pwm = try pwmBound();
    var caps: fw_pwm.Caps = .{};
    try std.testing.expectEqual(err_mod.ok, fw_pwm.getCaps(&pwm, &caps));
    try std.testing.expectEqual(@as(u8, fw_pwm_ra8_channel_count), caps.channel_count);
    try std.testing.expectEqual(@as(u8, fw_pwm_ra8_counter_bits), caps.counter_bits);
    try std.testing.expectEqual(std.math.maxInt(u32) - 1, caps.period_max);
    try std.testing.expect(caps.has_active_low);
}

test "output 10 not found; a full 32-bit period is out of range" {
    const pwm = try pwmBound();
    try std.testing.expectEqual(
        err_mod.not_found,
        fw_pwm.open(&pwm, outOf(fw_pwm_ra8_channel_count), test_period, fw_pwm.Polarity.active_high),
    );
    try std.testing.expectEqual(
        err_mod.out_of_range,
        fw_pwm.open(&pwm, outOf(test_ch), std.math.maxInt(u32), fw_pwm.Polarity.active_high),
    );
}

test "open active-high: GTPR, pin A on, stop low, duty zero, stopped" {
    mocks.ra8_fake_mmap_reset();
    const pwm = try pwmBound();
    const reg = soc.gpt.ra8_gpt(@intCast(test_ch)).?;
    try openHigh(&pwm, test_ch);
    try std.testing.expectEqual(test_period, reg.*.GTPR);
    try std.testing.expectEqual(test_gtior_high, reg.*.GTIOR & test_gtior_a_mask);
    try std.testing.expectEqual(@as(u32, 0), reg.*.GTCCR[test_ccr_a]);
    try std.testing.expectEqual(@as(u32, 0), reg.*.GTSTR);
    try std.testing.expectEqual(err_mod.ok, fw_pwm.close(&pwm, outOf(test_ch)));
}

test "open active-low: inverted pattern, stop level high" {
    mocks.ra8_fake_mmap_reset();
    const pwm = try pwmBound();
    try std.testing.expectEqual(
        err_mod.ok,
        fw_pwm.open(&pwm, outOf(test_ch_other), test_period, fw_pwm.Polarity.active_low),
    );
    try std.testing.expectEqual(
        test_gtior_low,
        soc.gpt.ra8_gpt(@intCast(test_ch_other)).?.GTIOR & test_gtior_a_mask,
    );
    try std.testing.expectEqual(err_mod.ok, fw_pwm.close(&pwm, outOf(test_ch_other)));
}

test "duty while stopped lands in GTCCRA and its buffer; full never matches" {
    mocks.ra8_fake_mmap_reset();
    const pwm = try pwmBound();
    const reg = soc.gpt.ra8_gpt(@intCast(test_ch)).?;
    try openHigh(&pwm, test_ch);
    try std.testing.expectEqual(err_mod.ok, fw_pwm.setDuty(&pwm, outOf(test_ch), test_half));
    try std.testing.expectEqual(test_half_cmp, reg.*.GTCCR[test_ccr_a]);
    try std.testing.expectEqual(test_half_cmp, reg.*.GTCCR[test_ccr_c]);
    try std.testing.expectEqual(err_mod.ok, fw_pwm.setDuty(&pwm, outOf(test_ch), fw_pwm.Duty.full));
    try std.testing.expectEqual(test_full_cmp, reg.*.GTCCR[test_ccr_a]);
    try std.testing.expectEqual(err_mod.ok, fw_pwm.close(&pwm, outOf(test_ch)));
}

test "duty while running goes to the buffer only; start/stop hit ch 7" {
    mocks.ra8_fake_mmap_reset();
    const pwm = try pwmBound();
    const reg = soc.gpt.ra8_gpt(@intCast(test_ch)).?;
    try openHigh(&pwm, test_ch);
    try std.testing.expectEqual(err_mod.ok, fw_pwm.start(&pwm, outOf(test_ch)));
    try std.testing.expectEqual(test_ch_bit, reg.*.GTSTR);
    try std.testing.expectEqual(err_mod.ok, fw_pwm.setDuty(&pwm, outOf(test_ch), test_quarter));
    try std.testing.expectEqual(test_quarter_cmp, reg.*.GTCCR[test_ccr_c]);
    try std.testing.expectEqual(@as(u32, 0), reg.*.GTCCR[test_ccr_a]);
    try std.testing.expectEqual(err_mod.ok, fw_pwm.stop(&pwm, outOf(test_ch)));
    try std.testing.expectEqual(test_ch_bit, reg.*.GTSTP);
    try std.testing.expectEqual(err_mod.ok, fw_pwm.close(&pwm, outOf(test_ch)));
}

test "set_period keeps the duty ratio" {
    mocks.ra8_fake_mmap_reset();
    const pwm = try pwmBound();
    const reg = soc.gpt.ra8_gpt(@intCast(test_ch)).?;
    try openHigh(&pwm, test_ch);
    try std.testing.expectEqual(err_mod.ok, fw_pwm.setDuty(&pwm, outOf(test_ch), test_half));
    try std.testing.expectEqual(err_mod.ok, fw_pwm.setPeriod(&pwm, outOf(test_ch), test_period_long));
    try std.testing.expectEqual(test_period_long, reg.*.GTPR);
    try std.testing.expectEqual(test_long_cmp, reg.*.GTCCR[test_ccr_a]);
    try std.testing.expectEqual(err_mod.ok, fw_pwm.close(&pwm, outOf(test_ch)));
}

test "double open busy; unopened refused; close frees for reopen" {
    mocks.ra8_fake_mmap_reset();
    const pwm = try pwmBound();
    try openHigh(&pwm, test_ch);
    try std.testing.expectEqual(
        err_mod.busy,
        fw_pwm.open(&pwm, outOf(test_ch), test_period, fw_pwm.Polarity.active_low),
    );
    try std.testing.expectEqual(err_mod.invalid_state, fw_pwm.start(&pwm, outOf(test_ch_other)));
    try std.testing.expectEqual(err_mod.invalid_state, fw_pwm.stop(&pwm, outOf(test_ch_other)));
    try std.testing.expectEqual(err_mod.invalid_state, fw_pwm.setDuty(&pwm, outOf(test_ch_other), 0));
    try std.testing.expectEqual(
        err_mod.invalid_state,
        fw_pwm.setPeriod(&pwm, outOf(test_ch_other), test_period),
    );
    try std.testing.expectEqual(err_mod.invalid_state, fw_pwm.close(&pwm, outOf(test_ch_other)));
    try std.testing.expectEqual(err_mod.ok, fw_pwm.close(&pwm, outOf(test_ch)));
    try openHigh(&pwm, test_ch);
    try std.testing.expectEqual(err_mod.ok, fw_pwm.close(&pwm, outOf(test_ch)));
}

test "a channel held by one adapter is busy and closed to the other" {
    mocks.ra8_fake_mmap_reset();
    const pwm = try pwmBound();
    var tmr: fw_timer.Timer = .{};
    try std.testing.expectEqual(err_mod.ok, if_ra8_gpt.abi.fw_timer_ra8_bind(&tmr));
    const tch: fw_timer.Ch = .{ .index = @intCast(test_ch) };

    try openHigh(&pwm, test_ch);
    try std.testing.expectEqual(
        err_mod.busy,
        fw_timer.open(&tmr, tch, fw_timer.Mode.free_run, test_period),
    );
    try std.testing.expectEqual(err_mod.invalid_state, fw_timer.stop(&tmr, tch));
    try std.testing.expectEqual(err_mod.invalid_state, fw_timer.close(&tmr, tch));
    try std.testing.expectEqual(err_mod.ok, fw_pwm.close(&pwm, outOf(test_ch)));

    try std.testing.expectEqual(
        err_mod.ok,
        fw_timer.open(&tmr, tch, fw_timer.Mode.free_run, test_period),
    );
    try std.testing.expectEqual(
        err_mod.busy,
        fw_pwm.open(&pwm, outOf(test_ch), test_period, fw_pwm.Polarity.active_high),
    );
    try std.testing.expectEqual(err_mod.invalid_state, fw_pwm.start(&pwm, outOf(test_ch)));
    try std.testing.expectEqual(err_mod.ok, fw_timer.close(&tmr, tch));
}
