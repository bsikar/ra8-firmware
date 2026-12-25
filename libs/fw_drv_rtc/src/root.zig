//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_drv_rtc`: Standalone zero-dependency pure-Zig RA8P1 RTC, VBATT
//! backup-domain, and calendar/timezone library.

pub const bus = @import("bus.zig");
pub const mock = @import("mock.zig");
pub const calendar = @import("calendar.zig");
pub const rtc = @import("rtc.zig");

pub const Error = bus.Error;
pub const RegBus = bus.RegBus;
pub const Clock = bus.Clock;
pub const MmioRegBus = bus.MmioRegBus;

pub const DateTime = calendar.DateTime;
pub const LocalTime = calendar.LocalTime;
pub const DstTransition = calendar.DstTransition;
pub const TimezoneRule = calendar.TimezoneRule;

pub const Ra8Rtc = rtc.Ra8Rtc;
pub const Config = rtc.Config;
pub const SubClockDrive = rtc.SubClockDrive;
pub const SupplySource = rtc.SupplySource;
pub const PowerPolicyWakeMode = rtc.PowerPolicyWakeMode;
pub const RetentionState = rtc.RetentionState;
pub const VbattStatus = rtc.VbattStatus;
pub const InitResult = rtc.InitResult;
pub const AlarmMatch = rtc.AlarmMatch;
pub const WakeSchedule = rtc.WakeSchedule;
pub const DriftTrimEncoding = rtc.DriftTrimEncoding;

comptime {
    _ = bus;
    _ = mock;
    _ = calendar;
    _ = rtc;
}

const std = @import("std");

test "fw_drv_rtc end-to-end UTC RTC -> local DST status bar, EXIF, and deep-sleep wakeup" {
    var rtc_hw = mock.MockRtcRegs{};
    var sysc_hw = mock.MockSyscRegs{};
    var clk = mock.MockClock{};

    var drv = Ra8Rtc.initHandle(rtc_hw.busView(), sysc_hw.busView(), clk.clock(), .{
        .drive = .low_power_2,
        .drift_trim_ppm_tenths = -150, // -15.0 ppm trim applied during cold init
    });
    const init_res = try drv.init();
    try std.testing.expect(!init_res.warm_start);
    try std.testing.expectEqual(SubClockDrive.low_power_2, init_res.somcr_sodrv);

    // Program UTC timestamp during US Eastern summer (EDT, UTC-4).
    const utc_dt = try calendar.parseIso8601Utc("2026-07-04T19:30:00Z");
    try drv.setDateTime(utc_dt);

    const epoch = try drv.getUnixSeconds();
    const local = try calendar.resolveLocalTime(epoch, TimezoneRule.us_eastern);
    try std.testing.expect(local.is_dst);

    var sb_time: [8]u8 = undefined;
    var sb_date: [12]u8 = undefined;
    var exif_buf: [19]u8 = undefined;
    try std.testing.expectEqualStrings("3:30 PM", try calendar.formatStatusBar12h(local.dt, &sb_time));
    try std.testing.expectEqualStrings("Sat, Jul 4", try calendar.formatStatusBarDate(local.dt, &sb_date));
    try std.testing.expectEqualStrings("2026:07:04 15:30:00", try calendar.formatExifTimestamp(local.dt, &exif_buf));

    // Schedule 1-hour deep-sleep wakeup and verify drift trim persisted.
    const wake = try drv.scheduleWakeAfterSeconds(3600, .deep_sleep);
    try std.testing.expectEqual(@as(u8, 20), wake.target_dt.hour);
    const trim = try drv.readDriftTrim();
    try std.testing.expect(trim.aadje);
    try std.testing.expect(!trim.aadjp_10s);
}
