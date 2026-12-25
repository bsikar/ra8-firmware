//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! `fw_drv_rtc`: Standalone zero-dependency pure-Zig RA8P1 RTC, VBATT
//! backup-domain, and calendar/timezone library.

pub const bus = @import("bus.zig");
pub const mock = @import("mock.zig");
pub const calendar = @import("calendar.zig");
pub const rtc = @import("rtc.zig");
pub const dst_engine = @import("dst_engine.zig");
pub const sntp_slew = @import("sntp_slew.zig");
pub const backup_health = @import("backup_health.zig");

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

pub const DstProfile = dst_engine.DstProfile;
pub const DstZone = dst_engine.DstZone;
pub const YearTransitions = dst_engine.YearTransitions;
pub const ResolvedLocal = dst_engine.ResolvedLocal;
pub const WallClockMapping = dst_engine.WallClockMapping;

pub const SntpSample = sntp_slew.SntpSample;
pub const SlewPolicy = sntp_slew.SlewPolicy;
pub const SntpAction = sntp_slew.SntpAction;
pub const SntpDecision = sntp_slew.SntpDecision;
pub const MonotonicSntpGuard = sntp_slew.MonotonicSntpGuard;

pub const BackupPayload = backup_health.BackupPayload;
pub const BackupReadStatus = backup_health.BackupReadStatus;
pub const BackupReadResult = backup_health.BackupReadResult;
pub const BackupSramStore = backup_health.BackupSramStore;
pub const OscillatorFaults = backup_health.OscillatorFaults;
pub const RecoveryAction = backup_health.RecoveryAction;
pub const HealthReport = backup_health.HealthReport;
pub const OscillatorHealthMonitor = backup_health.OscillatorHealthMonitor;

comptime {
    _ = bus;
    _ = mock;
    _ = calendar;
    _ = rtc;
    _ = dst_engine;
    _ = sntp_slew;
    _ = backup_health;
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

test "fw_drv_rtc Phase 2 end-to-end DST, monotonic SNTP slew, backup SRAM CRC-32, and osc health" {
    var rtc_hw = mock.MockRtcRegs{ .auto_tick_r64cnt = true };
    var sysc_hw = mock.MockSyscRegs{};
    var clk = mock.MockClock{};

    var drv = Ra8Rtc.initHandle(rtc_hw.busView(), sysc_hw.busView(), clk.clock(), .{});
    _ = try drv.init();

    var guard = MonotonicSntpGuard.init(.{ .base_trim_ppm_tenths = -50 });
    const zone = DstZone.eu_central;
    const t_eu_spring = try calendar.toUnixSeconds(.{ .year = 2026, .month = 3, .day = 29, .hour = 1, .minute = 0, .second = 0 });

    const init_dec = try guard.applySntpSample(&drv, .{ .server_epoch_utc = t_eu_spring }, zone);
    try std.testing.expectEqual(SntpAction.initial_step, init_dec.action);
    const local = try dst_engine.resolveUtc(init_dec.wall_after_utc, zone);
    try std.testing.expect(local.is_dst);
    try std.testing.expectEqual(@as(u8, 3), local.dt.hour);

    // Backward SNTP skew slews gently while preserving monotonic streak floor across backup SRAM save/load.
    const back_dec = try guard.applySntpSample(&drv, .{ .server_epoch_utc = t_eu_spring - 30 }, zone);
    try std.testing.expectEqual(SntpAction.slew_backward, back_dec.action);
    try std.testing.expectEqual(init_dec.streak_day_after, back_dec.streak_day_after);

    const store = BackupSramStore.init(sysc_hw.busView());
    _ = try store.save(.{
        .streak_epoch_sec = guard.streak_epoch_sec,
        .streak_day_index = guard.streak_day_index,
        .base_trim_ppm_tenths = -50,
        .tz_std_offset_min = zone.std_offset_min,
        .tz_profile = zone.profile,
        .tz_dst_delta_min = @intCast(zone.dst_delta_min),
    });
    const loaded = try store.load();
    try std.testing.expectEqual(BackupReadStatus.ok, loaded.status);
    try std.testing.expectEqual(guard.streak_day_index, loaded.payload.streak_day_index);

    const mon = OscillatorHealthMonitor{ .probe_delay_ms = 5, .probe_samples = 2 };
    const health = try mon.check(&drv);
    try std.testing.expect(health.healthy());
}
