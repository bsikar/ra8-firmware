//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! RTC calendar set/get and the hh:mm:ss alarm (RA8FW-854, was part of
//! ra8_rtc, now deleted). Exports live in src/rtc_calendar.zig. `hw` supplies
//! wait(reg, mask, expect) and infoVal(msg, value).

pub const ok: u16 = 0;
pub const invalid_arg: u16 = 0x103;

/// RTC calendar base year (2000).
pub const year_base: u16 = 2000;
/// RCR2.START, bit 0 (HUM Ch 26.2.21 p 1232).
pub const rcr2_start: u8 = 0x01;
/// Alarm field ENB, bit 7 (HUM Ch 26.2.10-26.2.12).
pub const alarm_enb: u8 = 0x80;
pub const alarm_max_hour: u8 = 23;
pub const alarm_max_min: u8 = 59;
pub const alarm_max_sec: u8 = 59;

/// `ra8_rtc_datetime_t`.
pub const Datetime = extern struct {
    year: u16 = 0,
    month: u8 = 0,
    day: u8 = 0,
    weekday: u8 = 0,
    hour: u8 = 0,
    minute: u8 = 0,
    second: u8 = 0,
};

/// Counter and alarm block, RTC base +0x00..+0x1F (`RRtcRegs`).
pub const Cal = extern struct {
    r64cnt: u8 = 0,
    _r0: u8 = 0,
    rseccnt: u8 = 0,
    _r1: u8 = 0,
    rmincnt: u8 = 0,
    _r2: u8 = 0,
    rhrcnt: u8 = 0,
    _r3: u8 = 0,
    rwkcnt: u8 = 0,
    _r4: u8 = 0,
    rdaycnt: u8 = 0,
    _r5: u8 = 0,
    rmoncnt: u8 = 0,
    _r6: u8 = 0,
    ryrcnt: u16 = 0,
    rsecar: u8 = 0,
    _r7: u8 = 0,
    rminar: u8 = 0,
    _r8: u8 = 0,
    rhrar: u8 = 0,
    _r9: u8 = 0,
    rwkar: u8 = 0,
    _ra: u8 = 0,
    rdayar: u8 = 0,
    _rb: u8 = 0,
    rmonar: u8 = 0,
    _rc: u8 = 0,
    ryrar: u16 = 0,
    ryraren: u8 = 0,
    _rd: u8 = 0,
};

comptime {
    if (@sizeOf(Datetime) != 8 or @offsetOf(Datetime, "second") != 7) @compileError("Datetime layout");
    if (@sizeOf(Cal) != 0x20) @compileError("Cal size");
    if (@offsetOf(Cal, "ryrcnt") != 0x0E or @offsetOf(Cal, "rsecar") != 0x10) @compileError("Cal counters");
    if (@offsetOf(Cal, "ryrar") != 0x1C or @offsetOf(Cal, "ryraren") != 0x1E) @compileError("Cal alarms");
}

fn bcdToBin(bcd: u8) u8 {
    return ((bcd >> 4) & 0x0F) * 10 + (bcd & 0x0F);
}

fn binToBcd(bin: u8) u8 {
    return ((bin / 10) << 4) | (bin % 10);
}

/// Count registers are written only while START = 0, then START is restored.
pub fn set(hw: anytype, cal: *volatile Cal, rcr2: *volatile u8, dt: *const Datetime) u16 {
    if (dt.year < year_base or dt.year > year_base + 99) return invalid_arg;
    if (dt.month == 0 or dt.month > 12) return invalid_arg;
    if (dt.day == 0 or dt.day > 31) return invalid_arg;
    if (dt.weekday > 6) return invalid_arg;
    if (dt.hour > alarm_max_hour or dt.minute > alarm_max_min or dt.second > alarm_max_sec) return invalid_arg;
    const saved = rcr2.*;
    rcr2.* = saved & ~rcr2_start;
    hw.wait(rcr2, rcr2_start, 0);
    cal.rseccnt = binToBcd(dt.second);
    cal.rmincnt = binToBcd(dt.minute);
    cal.rhrcnt = binToBcd(dt.hour);
    cal.rwkcnt = dt.weekday;
    cal.rdaycnt = binToBcd(dt.day);
    cal.rmoncnt = binToBcd(dt.month);
    cal.ryrcnt = binToBcd(@truncate(dt.year - year_base));
    rcr2.* = saved | rcr2_start;
    hw.wait(rcr2, rcr2_start, rcr2_start);
    hw.infoVal("rtc_set year", dt.year);
    return ok;
}

pub fn get(cal: *const volatile Cal, out: *Datetime) void {
    out.second = bcdToBin(cal.rseccnt);
    out.minute = bcdToBin(cal.rmincnt);
    out.hour = bcdToBin(cal.rhrcnt);
    out.weekday = cal.rwkcnt;
    out.day = bcdToBin(cal.rdaycnt);
    out.month = bcdToBin(cal.rmoncnt);
    out.year = year_base + bcdToBin(@truncate(cal.ryrcnt));
}

/// hh:mm:ss match with the date, weekday, month and year alarms wildcarded.
pub fn setAlarm(cal: *volatile Cal, alarm: *const Datetime) u16 {
    if (alarm.hour > alarm_max_hour or alarm.minute > alarm_max_min or alarm.second > alarm_max_sec) {
        return invalid_arg;
    }
    cal.rsecar = binToBcd(alarm.second) | alarm_enb;
    cal.rminar = binToBcd(alarm.minute) | alarm_enb;
    cal.rhrar = binToBcd(alarm.hour) | alarm_enb;
    cal.rwkar = 0;
    cal.rdayar = 0;
    cal.rmonar = 0;
    cal.ryrar = 0;
    cal.ryraren = 0;
    return ok;
}

const std = @import("std");
const test_sut = @This();

/// Records each wait's expected START value and the logged year.
const Hw = struct {
    waits: *std.ArrayList(u8),
    year: *u32,
    pub fn wait(self: Hw, _: *volatile u8, _: u8, expect: u8) void {
        self.waits.append(std.testing.allocator, expect) catch unreachable;
    }
    pub fn infoVal(self: Hw, _: [:0]const u8, value: u32) void {
        self.year.* = value;
    }
};

fn zeroCal() test_sut.Cal {
    return .{};
}

test "BCD round trips 0..99" {
    var i: u8 = 0;
    while (i < 100) : (i += 1) try std.testing.expectEqual(i, test_sut.bcdToBin(test_sut.binToBcd(i)));
    try std.testing.expectEqual(@as(u8, 0x59), test_sut.binToBcd(59));
}

test "set writes BCD counters with START dropped then restored, and get reads them back" {
    var waits: std.ArrayList(u8) = .empty;
    defer waits.deinit(std.testing.allocator);
    var year: u32 = 0;
    var cal = zeroCal();
    var rcr2: u8 = 0x41;
    const dt = test_sut.Datetime{ .year = 2026, .month = 10, .day = 6, .weekday = 2, .hour = 3, .minute = 45, .second = 9 };
    try std.testing.expectEqual(test_sut.ok, test_sut.set(Hw{ .waits = &waits, .year = &year }, &cal, &rcr2, &dt));
    try std.testing.expectEqualSlices(u8, &.{ 0, 1 }, waits.items);
    try std.testing.expectEqual(@as(u8, 0x41), rcr2);
    try std.testing.expectEqual(@as(u16, 0x26), cal.ryrcnt);
    try std.testing.expectEqual(@as(u8, 0x45), cal.rmincnt);
    try std.testing.expectEqual(@as(u32, 2026), year);
    var out: test_sut.Datetime = undefined;
    test_sut.get(&cal, &out);
    try std.testing.expectEqual(dt, out);
}

test "set rejects a year before 2000 without touching registers" {
    var waits: std.ArrayList(u8) = .empty;
    defer waits.deinit(std.testing.allocator);
    var year: u32 = 0;
    var cal = zeroCal();
    var rcr2: u8 = 0x41;
    const dt = test_sut.Datetime{ .year = 1999, .month = 1, .day = 1, .weekday = 0, .hour = 0, .minute = 0, .second = 0 };
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.set(Hw{ .waits = &waits, .year = &year }, &cal, &rcr2, &dt));
    try std.testing.expectEqual(@as(usize, 0), waits.items.len);
    try std.testing.expectEqual(@as(u8, 0x41), rcr2);
}

test "setAlarm enables hh:mm:ss, wildcards the date and checks ranges" {
    var cal = zeroCal();
    cal.rwkar = 0xFF;
    cal.ryraren = 0xFF;
    var a = test_sut.Datetime{ .year = 0, .month = 0, .day = 0, .weekday = 0, .hour = 23, .minute = 59, .second = 30 };
    try std.testing.expectEqual(test_sut.ok, test_sut.setAlarm(&cal, &a));
    try std.testing.expectEqual(@as(u8, 0xB0), cal.rsecar);
    try std.testing.expectEqual(@as(u8, 0xD9), cal.rminar);
    try std.testing.expectEqual(@as(u8, 0xA3), cal.rhrar);
    try std.testing.expectEqual(@as(u8, 0), cal.rwkar | cal.ryraren);
    a.hour = 24;
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.setAlarm(&cal, &a));
    a.hour = 0;
    a.second = 60;
    try std.testing.expectEqual(test_sut.invalid_arg, test_sut.setAlarm(&cal, &a));
}

test "set rejects out-of-range year and calendar fields without panicking or writing" {
    var waits: std.ArrayList(u8) = .empty;
    defer waits.deinit(std.testing.allocator);
    var year: u32 = 0;
    var cal = zeroCal();
    var rcr2: u8 = 0x41;
    const hw = Hw{ .waits = &waits, .year = &year };
    const bad_cases = [_]test_sut.Datetime{
        .{ .year = 2100, .month = 1, .day = 1, .weekday = 0, .hour = 0, .minute = 0, .second = 0 },
        .{ .year = 2160, .month = 1, .day = 1, .weekday = 0, .hour = 0, .minute = 0, .second = 0 },
        .{ .year = 2026, .month = 0, .day = 1, .weekday = 0, .hour = 0, .minute = 0, .second = 0 },
        .{ .year = 2026, .month = 13, .day = 1, .weekday = 0, .hour = 0, .minute = 0, .second = 0 },
        .{ .year = 2026, .month = 1, .day = 0, .weekday = 0, .hour = 0, .minute = 0, .second = 0 },
        .{ .year = 2026, .month = 1, .day = 32, .weekday = 0, .hour = 0, .minute = 0, .second = 0 },
        .{ .year = 2026, .month = 1, .day = 1, .weekday = 7, .hour = 0, .minute = 0, .second = 0 },
        .{ .year = 2026, .month = 1, .day = 1, .weekday = 0, .hour = 24, .minute = 0, .second = 0 },
        .{ .year = 2026, .month = 1, .day = 1, .weekday = 0, .hour = 0, .minute = 60, .second = 0 },
        .{ .year = 2026, .month = 1, .day = 1, .weekday = 0, .hour = 0, .minute = 0, .second = 200 },
    };
    for (bad_cases) |dt| {
        try std.testing.expectEqual(test_sut.invalid_arg, test_sut.set(hw, &cal, &rcr2, &dt));
    }
    try std.testing.expectEqual(@as(usize, 0), waits.items.len);
}
