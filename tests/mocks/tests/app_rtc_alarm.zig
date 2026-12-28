// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: RTC init + set + new ra8_rtc_set_alarm API.
//! Mirrors examples/ek_ra8d2/hil_needs_revalidation/rtc_alarm/src/main bring-up flow.

const std = @import("std");
const fw_err = @import("fw_core").err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const defs = @import("mock_test_defs.zig");

const rtc_alarm_year: u16 = 2026;
const test_rtc_app_seed_year_lo: u8 = 26;
const test_rtc_app_seed_month: u8 = 1;
const test_rtc_app_seed_day: u8 = 1;
const test_rtc_app_alarm_offset: u8 = 5;
const test_rtc_app_alarm_enb: u8 = 0x80;
const test_rtc_app_bad_hour: u8 = 25;
const test_rtc_app_bad_min: u8 = 60;
const test_rtc_app_bad_sec: u8 = 60;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
}

// MC/DC: Compound decision `set_alarm != ok || set_irq_enable != ok` (both ok vector).
test "rtc_alarm: arm +5 s alarm" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rtc_init());
    const seed: defs.Ra8RtcDatetime = .{
        .year = 2000 + @as(u16, test_rtc_app_seed_year_lo),
        .month = test_rtc_app_seed_month,
        .day = test_rtc_app_seed_day,
        .weekday = 0,
        .hour = 0,
        .minute = 0,
        .second = 0,
    };
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rtc_set(&seed));
    const alarm: defs.Ra8RtcDatetime = .{
        .year = seed.year,
        .month = seed.month,
        .day = seed.day,
        .weekday = 0,
        .hour = 0,
        .minute = 0,
        .second = test_rtc_app_alarm_offset,
    };
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rtc_set_alarm(&alarm));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rtc_set_irq_enable(@intCast(defs.ra8_rtc_irq_alarm)));
    // RSECAR low nibble holds 5 in BCD; bit 7 is the ENB flag.
    const rsecar = soc.rtc.ra8_rtc().*.RSECAR;
    try std.testing.expect((rsecar & test_rtc_app_alarm_enb) != 0);
    try std.testing.expectEqual(test_rtc_app_alarm_offset, rsecar & 0x0F);
}

// MC/DC: Decision `alarm == nullptr` (NULL vector).
test "rtc_alarm: NULL alarm rejected" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rtc_init());
    try std.testing.expectEqual(fw_err.null_ptr, hal.abi.ra8_rtc_set_alarm(null));
}

// MC/DC: Compound decision `hour > 23 || minute > 59 || second > 59` (Vectors B, C, D).
test "rtc_alarm: out-of-range fields rejected" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rtc_init());
    var a: defs.Ra8RtcDatetime = .{
        .year = rtc_alarm_year,
        .month = 1,
        .day = 1,
        .weekday = 0,
        .hour = test_rtc_app_bad_hour,
        .minute = 0,
        .second = 0,
    };
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rtc_set_alarm(&a));
    a.hour = 0;
    a.minute = test_rtc_app_bad_min;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rtc_set_alarm(&a));
    a.minute = 0;
    a.second = test_rtc_app_bad_sec;
    try std.testing.expectEqual(fw_err.invalid_arg, hal.abi.ra8_rtc_set_alarm(&a));
}

// MC/DC: Decision `(status & k_ra8_rtc_irq_alarm) == 0` (bit set + bit clear vectors).
test "rtc_alarm: status set + clear" {
    resetWorld();
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rtc_init());
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rtc_set_irq_enable(@intCast(defs.ra8_rtc_irq_alarm)));
    var status: u8 = 0;
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rtc_get_status(&status));
    try std.testing.expect((status & @as(u8, @intCast(defs.ra8_rtc_irq_alarm))) != 0);
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rtc_clear_status(@intCast(defs.ra8_rtc_irq_alarm)));
    try std.testing.expectEqual(fw_err.ok, hal.abi.ra8_rtc_get_status(&status));
    try std.testing.expect((status & @as(u8, @intCast(defs.ra8_rtc_irq_alarm))) == 0);
}
