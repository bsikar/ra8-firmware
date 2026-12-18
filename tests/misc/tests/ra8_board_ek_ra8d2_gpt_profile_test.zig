// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_board_ek_ra8d2_gpt_profile.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");
const board = @import("ra8_board_ek_ra8d2");
const fw_core = @import("fw_core");
const soc = @import("soc_ra8");

const k_test_period: u32 = 999;
const k_test_ch1_bit: u32 = 0x00000002;
const k_test_ch3_bit: u32 = 0x00000008;
const k_test_ch1: u8 = 1;
const k_test_ch3: u8 = 3;
const k_test_pfs_mask: u32 = 0x1F010000;
const k_test_pfs_gpt: u32 = 0x03010000;

fn resetState() void {
    c.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
}

fn pfsD6() u32 {
    const pin: c.ra8_port_pin_t = @intCast(c.k_ra8_board_arduino_d6);
    return soc.pfs.ra8_pfs_pmn(c.RA8_PIN_PORT(pin), c.RA8_PIN_PIN(pin)).?.*;
}

test "lookups: PWM 1,2,8; timers 0,3,4,5,6,7,9; past the end not found" {
    const k_pwm = [_]u8{ 1, 2, 8 };
    const k_timer = [_]u8{ 0, 3, 4, 5, 6, 7, 9 };
    var chip: u8 = 0;
    for (0..board.gpt_profile.pwm_count) |i| {
        try std.testing.expectEqual(c.k_ra8_ok, board.gpt_profile.pwmToChip(@intCast(i), &chip));
        try std.testing.expectEqual(k_pwm[i], chip);
    }
    for (0..board.gpt_profile.timer_count) |i| {
        try std.testing.expectEqual(c.k_ra8_ok, board.gpt_profile.timerToChip(@intCast(i), &chip));
        try std.testing.expectEqual(k_timer[i], chip);
    }
    try std.testing.expectEqual(c.k_ra8_err_not_found, board.gpt_profile.pwmToChip(board.gpt_profile.pwm_count, &chip));
    try std.testing.expectEqual(c.k_ra8_err_not_found, board.gpt_profile.timerToChip(board.gpt_profile.timer_count, &chip));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, board.gpt_profile.pwmToChip(0, null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, board.gpt_profile.timerToChip(0, null));
}

test "profile bind entry points reject null handles with invalid_arg" {
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, board.gpt_profile.timerProfileBind(null));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, board.gpt_profile.pwmProfileBind(null));
}

test "no GPT channel is both a board timer and a board PWM output" {
    for (0..board.gpt_profile.timer_count) |t| {
        var tc: u8 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, board.gpt_profile.timerToChip(@intCast(t), &tc));
        for (0..board.gpt_profile.pwm_count) |p| {
            var pc: u8 = 0;
            try std.testing.expectEqual(c.k_ra8_ok, board.gpt_profile.pwmToChip(@intCast(p), &pc));
            try std.testing.expect(tc != pc);
        }
    }
}

test "board handles report board counts and the chip's limits" {
    var tc = std.mem.zeroes(c.fw_timer_caps_t);
    var pc = std.mem.zeroes(c.fw_pwm_caps_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_get_caps(@as([*c]const c.fw_timer_t, @ptrCast(board.gpt_profile.timer())), &tc));
    try std.testing.expectEqual(@as(u8, board.gpt_profile.timer_count), tc.channel_count);
    try std.testing.expectEqual(std.math.maxInt(u32), tc.counter_max);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_get_caps(@as([*c]const c.fw_pwm_t, @ptrCast(board.gpt_profile.pwm())), &pc));
    try std.testing.expectEqual(@as(u8, board.gpt_profile.pwm_count), pc.channel_count);
    try std.testing.expectEqual(std.math.maxInt(u32) - 1, pc.period_max);
}

test "board timer 1 starts GPT3, and only GPT3" {
    resetState();
    const tmr = @as([*c]const c.fw_timer_t, @ptrCast(board.gpt_profile.timer()));
    const t1: c.fw_timer_ch_t = .{ .index = 1 };
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_open(tmr, t1, c.k_fw_timer_mode_free_run, k_test_period));
    try std.testing.expectEqual(k_test_period, soc.gpt.ra8_gpt(k_test_ch3).?.GTPR);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_start(tmr, t1));
    try std.testing.expectEqual(k_test_ch3_bit, soc.gpt.ra8_gpt(k_test_ch3).?.GTSTR);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_timer_close(tmr, t1));
    try std.testing.expectEqual(
        c.k_ra8_err_not_found,
        c.fw_timer_open(
            tmr,
            .{ .index = board.gpt_profile.timer_count },
            c.k_fw_timer_mode_free_run,
            k_test_period,
        ),
    );
}

test "board PWM 0 routes D6 to GPT1, claims it, releases on close" {
    resetState();
    const pwm = @as([*c]const c.fw_pwm_t, @ptrCast(board.gpt_profile.pwm()));
    const p0: c.fw_pwm_ch_t = .{ .index = board.gpt_profile.pwm_arduino_d6 };
    const d6: c.ra8_port_pin_t = @intCast(c.k_ra8_board_arduino_d6);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_open(pwm, p0, k_test_period, c.k_fw_pwm_pol_active_high));
    try std.testing.expectEqual(k_test_pfs_gpt, pfsD6() & k_test_pfs_mask);
    try std.testing.expect(fw_core.pin_validator.isClaimed(d6));
    try std.testing.expectEqual(k_test_period, soc.gpt.ra8_gpt(k_test_ch1).?.GTPR);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_start(pwm, p0));
    try std.testing.expectEqual(k_test_ch1_bit, soc.gpt.ra8_gpt(k_test_ch1).?.GTSTR);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_close(pwm, p0));
    try std.testing.expect(!fw_core.pin_validator.isClaimed(d6));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_open(pwm, p0, k_test_period, c.k_fw_pwm_pol_active_high));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_close(pwm, p0));
}

test "a D6 held by another driver fails the open and leaves GPT1 free" {
    resetState();
    const pwm = @as([*c]const c.fw_pwm_t, @ptrCast(board.gpt_profile.pwm()));
    const p0: c.fw_pwm_ch_t = .{ .index = board.gpt_profile.pwm_arduino_d6 };
    const d6: c.ra8_port_pin_t = @intCast(c.k_ra8_board_arduino_d6);
    try std.testing.expectEqual(c.k_ra8_ok, fw_core.pin_validator.claim(d6, "test.other"));
    try std.testing.expectEqual(c.k_ra8_err_gpio_conflict, c.fw_pwm_open(pwm, p0, k_test_period, c.k_fw_pwm_pol_active_high));
    try std.testing.expectEqual(c.k_ra8_err_invalid_state, c.fw_pwm_close(pwm, p0));
    try std.testing.expectEqual(c.k_ra8_ok, fw_core.pin_validator.release(d6));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_open(pwm, p0, k_test_period, c.k_fw_pwm_pol_active_high));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_pwm_close(pwm, p0));
}
