//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap RA8D2 VBATT Hardware RTC (32.768 kHz) wake-on-schedule engine,
//! CRC32-protected MRAM persistence, 16 A safety relay Standby (<0.5 W) control,
//! and 45-60 min auto-sleep inactivity timer. Works completely offline even
//! when Wi-Fi or Cortex-M85 is unavailable.

const std = @import("std");

pub const schedule_magic: u32 = 0x4553_574B; // "ESWK"
pub const schedule_version: u16 = 1;
pub const min_auto_sleep_min: u8 = 45;
pub const max_auto_sleep_min: u8 = 60;
pub const default_auto_sleep_min: u8 = 45;

/// Calendar timestamp matching RA8D2 VBATT RTC (`RSECCNT..RYRCNT`).
pub const RtcDatetime = extern struct {
    year: u16 = 2026,
    month: u8 = 1,
    day: u8 = 1,
    /// Day of week: 0 = Sunday .. 6 = Saturday.
    weekday: u8 = 0,
    hour: u8 = 0,
    minute: u8 = 0,
    second: u8 = 0,

    pub fn isValid(self: RtcDatetime) bool {
        return self.year >= 2020 and self.year <= 2099 and
            self.month >= 1 and self.month <= 12 and
            self.day >= 1 and self.day <= 31 and
            self.weekday <= 6 and
            self.hour <= 23 and
            self.minute <= 59 and
            self.second <= 59;
    }
};

/// Single weekday wake alarm entry (0 = Sunday .. 6 = Saturday).
pub const DayWakeEntry = extern struct {
    enabled: u8 = 0,
    hour: u8 = 6,
    minute: u8 = 15,
    reserved: u8 = 0,

    pub fn isValid(self: DayWakeEntry) bool {
        return (self.enabled == 0 or self.enabled == 1) and
            self.hour <= 23 and
            self.minute <= 59;
    }
};

/// Fixed-size MRAM persistence record protected by IEEE CRC32.
/// Written atomically to RA8D2 M33 MRAM (non-volatile across power loss).
pub const MramScheduleRecord = extern struct {
    magic: u32 = schedule_magic,
    version: u16 = schedule_version,
    auto_sleep_min: u8 = default_auto_sleep_min,
    reserved0: u8 = 0,
    seq: u32 = 1,
    days: [7]DayWakeEntry = @splat(DayWakeEntry{}),
    crc32: u32 = 0,

    comptime {
        std.debug.assert(@sizeOf(MramScheduleRecord) == 44);
    }

    pub fn computeCrc(self: *const MramScheduleRecord) u32 {
        const bytes = std.mem.asBytes(self);
        // CRC covers all fields prior to the trailing 4-byte `crc32`.
        return crc32Ieee(bytes[0..@offsetOf(MramScheduleRecord, "crc32")]);
    }

    pub fn seal(self: *MramScheduleRecord) void {
        self.magic = schedule_magic;
        self.version = schedule_version;
        self.auto_sleep_min = clampAutoSleepMin(self.auto_sleep_min);
        self.crc32 = self.computeCrc();
    }

    pub fn isValid(self: *const MramScheduleRecord) bool {
        if (self.magic != schedule_magic or self.version != schedule_version) return false;
        if (self.auto_sleep_min < min_auto_sleep_min or self.auto_sleep_min > max_auto_sleep_min) return false;
        for (self.days) |d| {
            if (!d.isValid()) return false;
        }
        return self.crc32 == self.computeCrc();
    }
};

/// Next scheduled RTC hardware alarm target computed by M33.
pub const NextAlarm = struct {
    weekday: u8,
    hour: u8,
    minute: u8,
    second: u8 = 0,
};

pub fn clampAutoSleepMin(minutes: u8) u8 {
    return std.math.clamp(minutes, min_auto_sleep_min, max_auto_sleep_min);
}

/// Encode binary `0..99` to BCD for RA8D2 RTC registers (R01UH1065EJ RTC section).
pub fn binToBcd(val: u8) u8 {
    const tens = (val / 10) & 0x0F;
    const ones = (val % 10) & 0x0F;
    return (tens << 4) | ones;
}

/// Decode BCD byte from RA8D2 RTC registers to binary `0..99`.
pub fn bcdToBin(bcd: u8) u8 {
    return ((bcd >> 4) * 10) + (bcd & 0x0F);
}

/// Pure-Zig zero-heap IEEE 802.3 CRC32 (tableless bit-loop for tiny MRAM record).
pub fn crc32Ieee(data: []const u8) u32 {
    var crc: u32 = 0xFFFF_FFFF;
    for (data) |byte| {
        crc ^= @as(u32, byte);
        var bit: u4 = 0;
        while (bit < 8) : (bit += 1) {
            const mask = -%@as(u32, crc & 1);
            crc = (crc >> 1) ^ (0xEDB8_8320 & mask);
        }
    }
    return ~crc;
}

/// Standby / Wake-on-Schedule + Auto-Sleep controller running locally on M33.
pub const WakeScheduleController = struct {
    record: MramScheduleRecord = .{},
    last_activity_ms: u32 = 0,
    last_fired_day: u8 = 0xFF,
    last_fired_hour: u8 = 0xFF,
    last_fired_minute: u8 = 0xFF,

    pub fn initDefault(now_ms: u32) WakeScheduleController {
        var rec = MramScheduleRecord{};
        rec.seal();
        return .{
            .record = rec,
            .last_activity_ms = now_ms,
        };
    }

    /// Load a schedule from MRAM; falls back safely to disabled default if corrupt.
    pub fn loadFromMram(raw: MramScheduleRecord, now_ms: u32) WakeScheduleController {
        if (raw.isValid()) {
            return .{
                .record = raw,
                .last_activity_ms = now_ms,
            };
        }
        return initDefault(now_ms);
    }

    /// Update 7-day wake entries and auto-sleep timeout, sealing a new MRAM record.
    pub fn updateSchedule(
        self: *WakeScheduleController,
        days: [7]DayWakeEntry,
        auto_sleep_min: u8,
    ) bool {
        for (days) |d| {
            if (!d.isValid()) return false;
        }
        self.record.days = days;
        if (auto_sleep_min != 0) {
            self.record.auto_sleep_min = clampAutoSleepMin(auto_sleep_min);
        }
        self.record.seq +%= 1;
        self.record.seal();
        return true;
    }

    pub fn noteActivity(self: *WakeScheduleController, now_ms: u32) void {
        self.last_activity_ms = now_ms;
    }

    /// Remaining seconds before auto-sleep opens the 16 A safety relay.
    pub fn autoSleepRemainingSec(self: *const WakeScheduleController, now_ms: u32) u16 {
        const timeout_ms: u32 = @as(u32, self.record.auto_sleep_min) * 60_000;
        const elapsed = now_ms -% self.last_activity_ms;
        if (elapsed >= timeout_ms) return 0;
        return @intCast((timeout_ms - elapsed) / 1000);
    }

    /// Returns true when inactivity has exceeded the configured 45-60 min timeout.
    pub fn isAutoSleepExpired(self: *const WakeScheduleController, now_ms: u32) bool {
        const timeout_ms: u32 = @as(u32, self.record.auto_sleep_min) * 60_000;
        return (now_ms -% self.last_activity_ms) >= timeout_ms;
    }

    /// Check whether the current VBATT RTC timestamp triggers a scheduled wake
    /// (fires at most once per weekday/hour/minute so standby can re-enter cleanly).
    pub fn checkWakeMatch(self: *WakeScheduleController, now_rtc: RtcDatetime) bool {
        if (!now_rtc.isValid()) return false;
        const entry = self.record.days[now_rtc.weekday];
        if (entry.enabled == 0) return false;
        if (now_rtc.hour == entry.hour and now_rtc.minute == entry.minute) {
            if (self.last_fired_day == now_rtc.weekday and
                self.last_fired_hour == now_rtc.hour and
                self.last_fired_minute == now_rtc.minute)
            {
                return false;
            }
            self.last_fired_day = now_rtc.weekday;
            self.last_fired_hour = now_rtc.hour;
            self.last_fired_minute = now_rtc.minute;
            return true;
        }
        return false;
    }

    /// Compute the next enabled hardware RTC alarm strictly after `now_rtc` so
    /// M33 can arm RA8D2 `RWKAR`/`RHRAR`/`RMINAR` before entering Standby.
    pub fn nextAlarmAfter(self: *const WakeScheduleController, now_rtc: RtcDatetime) ?NextAlarm {
        if (!now_rtc.isValid()) return null;
        const now_min: u16 = @as(u16, now_rtc.hour) * 60 + @as(u16, now_rtc.minute);
        var offset: u8 = 0;
        while (offset < 8) : (offset += 1) {
            const wd: u8 = (now_rtc.weekday + offset) % 7;
            const entry = self.record.days[wd];
            if (entry.enabled == 0) continue;
            const entry_min: u16 = @as(u16, entry.hour) * 60 + @as(u16, entry.minute);
            if (offset == 0 and entry_min <= now_min) continue;
            return .{
                .weekday = wd,
                .hour = entry.hour,
                .minute = entry.minute,
                .second = 0,
            };
        }
        return null;
    }
};

test "MramScheduleRecord CRC32 detects bit corruption and validates sealed records" {
    var rec = MramScheduleRecord{};
    rec.days[1] = .{ .enabled = 1, .hour = 6, .minute = 15 };
    rec.auto_sleep_min = 50;
    rec.seal();
    try std.testing.expect(rec.isValid());

    // Flip a single bit -> CRC rejects corrupt MRAM payload.
    rec.days[1].minute ^= 1;
    try std.testing.expect(!rec.isValid());

    // Corrupt record falls back safely to disabled default on boot.
    const ctrl = WakeScheduleController.loadFromMram(rec, 0);
    try std.testing.expect(ctrl.record.isValid());
    try std.testing.expectEqual(@as(u8, 0), ctrl.record.days[1].enabled);
}

test "WakeScheduleController wakes once on scheduled 6:15 AM match and computes next alarm" {
    var ctrl = WakeScheduleController.initDefault(0);
    var days: [7]DayWakeEntry = @splat(.{});
    days[1] = .{ .enabled = 1, .hour = 6, .minute = 15 }; // Monday 06:15
    days[3] = .{ .enabled = 1, .hour = 7, .minute = 0 }; // Wednesday 07:00
    try std.testing.expect(ctrl.updateSchedule(days, 45));

    // Sunday 22:00 -> next alarm is Monday 06:15.
    const sun_night = RtcDatetime{ .year = 2026, .month = 12, .day = 27, .weekday = 0, .hour = 22, .minute = 0, .second = 0 };
    const next0 = ctrl.nextAlarmAfter(sun_night).?;
    try std.testing.expectEqual(@as(u8, 1), next0.weekday);
    try std.testing.expectEqual(@as(u8, 6), next0.hour);
    try std.testing.expectEqual(@as(u8, 15), next0.minute);

    // Monday 06:15:00 fires exactly once.
    const mon_wake = RtcDatetime{ .year = 2026, .month = 12, .day = 28, .weekday = 1, .hour = 6, .minute = 15, .second = 0 };
    try std.testing.expect(ctrl.checkWakeMatch(mon_wake));
    try std.testing.expect(!ctrl.checkWakeMatch(mon_wake));

    // After Monday 06:15, next alarm is Wednesday 07:00.
    const next1 = ctrl.nextAlarmAfter(mon_wake).?;
    try std.testing.expectEqual(@as(u8, 3), next1.weekday);
    try std.testing.expectEqual(@as(u8, 7), next1.hour);
}

test "Auto-sleep enforces 45-60 min clamp and expires on inactivity" {
    var ctrl = WakeScheduleController.initDefault(1_000);
    // Clamps below 45 min -> 45 min, above 60 min -> 60 min.
    try std.testing.expectEqual(@as(u8, 45), clampAutoSleepMin(10));
    try std.testing.expectEqual(@as(u8, 60), clampAutoSleepMin(120));

    try std.testing.expect(!ctrl.isAutoSleepExpired(1_000 + 44 * 60_000));
    try std.testing.expect(ctrl.isAutoSleepExpired(1_000 + 45 * 60_000));

    // Activity resets the inactivity timer.
    ctrl.noteActivity(1_000 + 45 * 60_000);
    try std.testing.expect(!ctrl.isAutoSleepExpired(1_000 + 50 * 60_000));
}

test "RTC BCD conversion round-trips 0..99" {
    var v: u8 = 0;
    while (v < 100) : (v += 1) {
        try std.testing.expectEqual(v, bcdToBin(binToBcd(v)));
    }
}

test "WakeScheduleController wraps Saturday to Sunday and returns null when all disabled" {
    var ctrl = WakeScheduleController.initDefault(0);
    const sat_late = RtcDatetime{ .year = 2026, .month = 12, .day = 26, .weekday = 6, .hour = 23, .minute = 30, .second = 0 };
    try std.testing.expect(ctrl.nextAlarmAfter(sat_late) == null);

    var days: [7]DayWakeEntry = @splat(.{});
    days[0] = .{ .enabled = 1, .hour = 7, .minute = 30 }; // Sunday 07:30
    try std.testing.expect(ctrl.updateSchedule(days, 60));
    const next = ctrl.nextAlarmAfter(sat_late).?;
    try std.testing.expectEqual(@as(u8, 0), next.weekday);
    try std.testing.expectEqual(@as(u8, 7), next.hour);
    try std.testing.expectEqual(@as(u8, 30), next.minute);
    try std.testing.expectEqual(@as(u8, 60), ctrl.record.auto_sleep_min);
}

test "WakeScheduleController rejects invalid hours and minutes" {
    var ctrl = WakeScheduleController.initDefault(0);
    var bad: [7]DayWakeEntry = @splat(.{});
    bad[0] = .{ .enabled = 1, .hour = 24, .minute = 0 };
    try std.testing.expect(!ctrl.updateSchedule(bad, 45));
    bad[0] = .{ .enabled = 1, .hour = 6, .minute = 60 };
    try std.testing.expect(!ctrl.updateSchedule(bad, 45));
}
