// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: RTC init + set + new ra8_rtc_set_alarm API.
//! Mirrors examples/ek_ra8d2/hil_needs_revalidation/rtc_alarm/src/main.c bring-up flow.

const std = @import("std");
const c = @import("mocks_part2_compat");
const hal_rtc = @import("ra8_hal_ext").rtc(c);

const k_rtc_alarm_year: u16 = 2026;
const k_test_rtc_app_seed_year_lo: u8 = 26;
const k_test_rtc_app_seed_month: u8 = 1;
const k_test_rtc_app_seed_day: u8 = 1;
const k_test_rtc_app_alarm_offset: u8 = 5;
const k_test_rtc_app_alarm_enb: u8 = 0x80;
const k_test_rtc_app_bad_hour: u8 = 25;
const k_test_rtc_app_bad_min: u8 = 60;
const k_test_rtc_app_bad_sec: u8 = 60;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
}

// MC/DC: Compound decision `set_alarm != ok || set_irq_enable != ok` (both ok vector).
test "rtc_alarm: arm +5 s alarm" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_init());
    const seed: hal_rtc.ra8_rtc_datetime_t = .{
        .year = 2000 + @as(u16, k_test_rtc_app_seed_year_lo),
        .month = k_test_rtc_app_seed_month,
        .day = k_test_rtc_app_seed_day,
        .weekday = 0,
        .hour = 0,
        .minute = 0,
        .second = 0,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_set(&seed));
    const alarm: hal_rtc.ra8_rtc_datetime_t = .{
        .year = seed.year,
        .month = seed.month,
        .day = seed.day,
        .weekday = 0,
        .hour = 0,
        .minute = 0,
        .second = k_test_rtc_app_alarm_offset,
    };
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_set_alarm(&alarm));
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_set_irq_enable(@intCast(hal_rtc.k_ra8_rtc_irq_alarm)));
    // RSECAR low nibble holds 5 in BCD; bit 7 is the ENB flag.
    const rsecar = c.ra8_rtc().*.RSECAR;
    try std.testing.expect((rsecar & k_test_rtc_app_alarm_enb) != 0);
    try std.testing.expectEqual(k_test_rtc_app_alarm_offset, rsecar & 0x0F);
}

// MC/DC: Decision `alarm == nullptr` (NULL vector).
test "rtc_alarm: NULL alarm rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_init());
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal_rtc.ra8_rtc_set_alarm(null));
}

// MC/DC: Compound decision `hour > 23 || minute > 59 || second > 59` (Vectors B, C, D).
test "rtc_alarm: out-of-range fields rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_init());
    var a: hal_rtc.ra8_rtc_datetime_t = .{
        .year = k_rtc_alarm_year,
        .month = 1,
        .day = 1,
        .weekday = 0,
        .hour = k_test_rtc_app_bad_hour,
        .minute = 0,
        .second = 0,
    };
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_rtc.ra8_rtc_set_alarm(&a));
    a.hour = 0;
    a.minute = k_test_rtc_app_bad_min;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_rtc.ra8_rtc_set_alarm(&a));
    a.minute = 0;
    a.second = k_test_rtc_app_bad_sec;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal_rtc.ra8_rtc_set_alarm(&a));
}

// MC/DC: Decision `(status & k_ra8_rtc_irq_alarm) == 0` (bit set + bit clear vectors).
test "rtc_alarm: status set + clear" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_init());
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_set_irq_enable(@intCast(hal_rtc.k_ra8_rtc_irq_alarm)));
    var status: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_get_status(&status));
    try std.testing.expect((status & @as(u8, @intCast(hal_rtc.k_ra8_rtc_irq_alarm))) != 0);
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_clear_status(@intCast(hal_rtc.k_ra8_rtc_irq_alarm)));
    try std.testing.expectEqual(c.k_ra8_ok, hal_rtc.ra8_rtc_get_status(&status));
    try std.testing.expect((status & @as(u8, @intCast(hal_rtc.k_ra8_rtc_irq_alarm))) == 0);
}
