//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig leap-year/ISO-8601 UTC <-> Unix epoch converter (years 1970..2099),
//! DST-safe local timezone rules, and human-readable E-Ink status bar and EXIF
//! timestamp formatters. Zero dynamic allocation; Cortex-M85 freestanding-safe.

const std = @import("std");
const bus = @import("bus.zig");

pub const Error = bus.Error;

pub const min_year: u16 = 1970;
pub const max_year: u16 = 2099;
pub const min_epoch: i64 = 0; // 1970-01-01T00:00:00Z
pub const max_epoch: i64 = 4_102_444_799; // 2099-12-31T23:59:59Z

pub const seconds_per_minute: i64 = 60;
pub const seconds_per_hour: i64 = 3_600;
pub const seconds_per_day: i64 = 86_400;

/// Calendar timestamp in 24-hour format. `weekday` uses 0 = Sunday .. 6 = Saturday
/// matching the RA8P1 `RWKCNT` hardware register encoding.
pub const DateTime = struct {
    year: u16,
    month: u8,
    day: u8,
    hour: u8 = 0,
    minute: u8 = 0,
    second: u8 = 0,
    weekday: u8 = 0,
};

/// Local wall-clock time resolved from UTC epoch + `TimezoneRule`.
pub const LocalTime = struct {
    dt: DateTime,
    offset_min: i16,
    is_dst: bool,
};

/// Annual DST transition point expressed in the pre-transition local wall clock.
/// `nth_weekday`: 1..4 for 1st..4th occurrence in `month`, or -1 for the last.
/// `weekday`: 0 = Sunday .. 6 = Saturday.
pub const DstTransition = struct {
    month: u8,
    nth_weekday: i8,
    weekday: u8,
    local_hour: u8,
};

/// Timezone rule with standard offset, DST offset, and optional annual DST rules.
pub const TimezoneRule = struct {
    std_offset_min: i16,
    dst_offset_min: i16,
    dst_start: ?DstTransition = null,
    dst_end: ?DstTransition = null,

    pub const utc: TimezoneRule = .{
        .std_offset_min = 0,
        .dst_offset_min = 0,
    };

    /// US Eastern: EST (UTC-5) / EDT (UTC-4), 2nd Sun Mar 02:00 -> 1st Sun Nov 02:00.
    pub const us_eastern: TimezoneRule = .{
        .std_offset_min = -300,
        .dst_offset_min = -240,
        .dst_start = .{ .month = 3, .nth_weekday = 2, .weekday = 0, .local_hour = 2 },
        .dst_end = .{ .month = 11, .nth_weekday = 1, .weekday = 0, .local_hour = 2 },
    };

    /// US Central: CST (UTC-6) / CDT (UTC-5).
    pub const us_central: TimezoneRule = .{
        .std_offset_min = -360,
        .dst_offset_min = -300,
        .dst_start = .{ .month = 3, .nth_weekday = 2, .weekday = 0, .local_hour = 2 },
        .dst_end = .{ .month = 11, .nth_weekday = 1, .weekday = 0, .local_hour = 2 },
    };

    /// US Pacific: PST (UTC-8) / PDT (UTC-7).
    pub const us_pacific: TimezoneRule = .{
        .std_offset_min = -480,
        .dst_offset_min = -420,
        .dst_start = .{ .month = 3, .nth_weekday = 2, .weekday = 0, .local_hour = 2 },
        .dst_end = .{ .month = 11, .nth_weekday = 1, .weekday = 0, .local_hour = 2 },
    };

    /// Central European Time: CET (UTC+1) / CEST (UTC+2), last Sun Mar 02:00 -> last Sun Oct 03:00.
    pub const eu_central: TimezoneRule = .{
        .std_offset_min = 60,
        .dst_offset_min = 120,
        .dst_start = .{ .month = 3, .nth_weekday = -1, .weekday = 0, .local_hour = 2 },
        .dst_end = .{ .month = 10, .nth_weekday = -1, .weekday = 0, .local_hour = 3 },
    };

    /// Japan Standard Time: JST (UTC+9), no DST.
    pub const asia_tokyo: TimezoneRule = .{
        .std_offset_min = 540,
        .dst_offset_min = 540,
    };

    /// Australia Eastern (Southern Hemisphere): AEST (UTC+10) / AEDT (UTC+11),
    /// 1st Sun Oct 02:00 -> 1st Sun Apr 03:00.
    pub const au_sydney: TimezoneRule = .{
        .std_offset_min = 600,
        .dst_offset_min = 660,
        .dst_start = .{ .month = 10, .nth_weekday = 1, .weekday = 0, .local_hour = 2 },
        .dst_end = .{ .month = 4, .nth_weekday = 1, .weekday = 0, .local_hour = 3 },
    };
};

pub fn isLeapYear(year: u16) bool {
    return (year % 4 == 0) and ((year % 100 != 0) or (year % 400 == 0));
}

pub fn daysInMonth(year: u16, month: u8) u8 {
    return switch (month) {
        1, 3, 5, 7, 8, 10, 12 => 31,
        4, 6, 9, 11 => 30,
        2 => if (isLeapYear(year)) 29 else 28,
        else => 0,
    };
}

pub fn isValidDateTime(dt: DateTime) bool {
    if (dt.year < min_year or dt.year > max_year) return false;
    if (dt.month < 1 or dt.month > 12) return false;
    const max_d = daysInMonth(dt.year, dt.month);
    if (dt.day < 1 or dt.day > max_d) return false;
    if (dt.hour > 23 or dt.minute > 59 or dt.second > 59) return false;
    if (dt.weekday > 6) return false;
    return true;
}

/// Howard Hinnant days-from-civil algorithm: days since 1970-01-01.
fn daysFromCivil(year: u16, month: u8, day: u8) i64 {
    var y: i64 = @intCast(year);
    const m: i64 = @intCast(month);
    const d: i64 = @intCast(day);
    if (m <= 2) y -= 1;
    const era: i64 = @divFloor(y, 400);
    const yoe: i64 = y - era * 400; // [0, 399]
    const mp: i64 = m + (if (m > 2) @as(i64, -3) else @as(i64, 9)); // [0, 11]
    const doy: i64 = @divFloor(153 * mp + 2, 5) + d - 1; // [0, 365]
    const doe: i64 = yoe * 365 + @divFloor(yoe, 4) - @divFloor(yoe, 100) + doy;
    return era * 146_097 + doe - 719_468;
}

/// Howard Hinnant civil-from-days algorithm: inverse of `daysFromCivil`.
fn civilFromDays(days_since_epoch: i64) struct { year: u16, month: u8, day: u8 } {
    const z: i64 = days_since_epoch + 719_468;
    const era: i64 = @divFloor(z, 146_097);
    const doe: i64 = z - era * 146_097;
    const yoe: i64 = @divFloor(
        doe - @divFloor(doe, 1460) + @divFloor(doe, 36_524) - @divFloor(doe, 146_096),
        365,
    );
    var y: i64 = yoe + era * 400;
    const doy: i64 = doe - (365 * yoe + @divFloor(yoe, 4) - @divFloor(yoe, 100));
    const mp: i64 = @divFloor(5 * doy + 2, 153);
    const d: i64 = doy - @divFloor(153 * mp + 2, 5) + 1;
    const m: i64 = mp + (if (mp < 10) @as(i64, 3) else @as(i64, -9));
    if (m <= 2) y += 1;
    return .{
        .year = @intCast(y),
        .month = @intCast(m),
        .day = @intCast(d),
    };
}

/// Returns day of week: 0 = Sunday .. 6 = Saturday.
/// 1970-01-01 was a Thursday (4).
pub fn dayOfWeek(year: u16, month: u8, day: u8) u8 {
    const days = daysFromCivil(year, month, day);
    const dow = @mod(days + 4, 7);
    return @intCast(dow);
}

/// Converts a UTC `DateTime` (1970..2099) into Unix epoch seconds.
pub fn toUnixSeconds(dt: DateTime) Error!i64 {
    if (!isValidDateTime(dt)) return error.InvalidArg;
    const days = daysFromCivil(dt.year, dt.month, dt.day);
    return days * seconds_per_day +
        @as(i64, dt.hour) * seconds_per_hour +
        @as(i64, dt.minute) * seconds_per_minute +
        @as(i64, dt.second);
}

/// Converts Unix epoch seconds (1970-01-01T00:00:00Z .. 2099-12-31T23:59:59Z)
/// into a UTC `DateTime` with `weekday` populated.
pub fn fromUnixSeconds(epoch: i64) Error!DateTime {
    if (epoch < min_epoch or epoch > max_epoch) return error.OutOfRange;
    const days = @divFloor(epoch, seconds_per_day);
    const rem = @mod(epoch, seconds_per_day);
    const civil = civilFromDays(days);
    const dow: u8 = @intCast(@mod(days + 4, 7));
    return .{
        .year = civil.year,
        .month = civil.month,
        .day = civil.day,
        .hour = @intCast(@divFloor(rem, seconds_per_hour)),
        .minute = @intCast(@divFloor(@mod(rem, seconds_per_hour), seconds_per_minute)),
        .second = @intCast(@mod(rem, seconds_per_minute)),
        .weekday = dow,
    };
}

/// Resolves the calendar day-of-month for an Nth or last weekday rule.
fn resolveTransitionDay(year: u16, rule: DstTransition) Error!u8 {
    if (rule.month < 1 or rule.month > 12 or rule.weekday > 6 or rule.local_hour > 23) {
        return error.InvalidArg;
    }
    const dim = daysInMonth(year, rule.month);
    if (rule.nth_weekday >= 1 and rule.nth_weekday <= 4) {
        const first_dow = dayOfWeek(year, rule.month, 1);
        const delta: u8 = (rule.weekday + 7 - first_dow) % 7;
        const n: u8 = @intCast(rule.nth_weekday);
        const day = 1 + delta + (n - 1) * 7;
        if (day > dim) return error.InvalidArg;
        return day;
    }
    if (rule.nth_weekday == -1) {
        const last_dow = dayOfWeek(year, rule.month, dim);
        const back: u8 = (last_dow + 7 - rule.weekday) % 7;
        return dim - back;
    }
    return error.InvalidArg;
}

/// Computes the exact UTC epoch second at which `rule` triggers in `year`
/// given the offset `pre_offset_min` active immediately prior to transition.
fn transitionEpochUtc(year: u16, rule: DstTransition, pre_offset_min: i16) Error!i64 {
    const day = try resolveTransitionDay(year, rule);
    const local_as_utc = try toUnixSeconds(.{
        .year = year,
        .month = rule.month,
        .day = day,
        .hour = rule.local_hour,
        .minute = 0,
        .second = 0,
    });
    return local_as_utc - @as(i64, pre_offset_min) * seconds_per_minute;
}

/// Resolves a UTC Unix timestamp into local wall-clock time using `tz`.
/// Handles both Northern and Southern Hemisphere DST rules without ambiguity.
pub fn resolveLocalTime(epoch_utc: i64, tz: TimezoneRule) Error!LocalTime {
    if (epoch_utc < min_epoch or epoch_utc > max_epoch) return error.OutOfRange;
    if (tz.std_offset_min < -720 or tz.std_offset_min > 840 or
        tz.dst_offset_min < -720 or tz.dst_offset_min > 840)
    {
        return error.InvalidArg;
    }

    var is_dst = false;
    if (tz.dst_start) |start_rule| {
        if (tz.dst_end) |end_rule| {

            // Determine candidate local year using standard offset first.
            const approx_std = epoch_utc + @as(i64, tz.std_offset_min) * seconds_per_minute;
            const clamped_approx = std.math.clamp(approx_std, min_epoch, max_epoch);
            const approx_dt = try fromUnixSeconds(clamped_approx);
            const yr = approx_dt.year;

            const start_utc = try transitionEpochUtc(yr, start_rule, tz.std_offset_min);
            const end_utc = try transitionEpochUtc(yr, end_rule, tz.dst_offset_min);

            if (start_utc < end_utc) {
                // Northern Hemisphere: DST active in [start_utc, end_utc)
                is_dst = (epoch_utc >= start_utc) and (epoch_utc < end_utc);
            } else {
                // Southern Hemisphere: DST active outside [end_utc, start_utc)
                is_dst = (epoch_utc >= start_utc) or (epoch_utc < end_utc);
            }
        }
    }

    const offset_min = if (is_dst) tz.dst_offset_min else tz.std_offset_min;
    const local_epoch = epoch_utc + @as(i64, offset_min) * seconds_per_minute;
    const local_dt = try fromUnixSeconds(local_epoch);
    return .{
        .dt = local_dt,
        .offset_min = offset_min,
        .is_dst = is_dst,
    };
}

fn write2Digits(dst: []u8, value: u8) void {
    dst[0] = '0' + (value / 10) % 10;
    dst[1] = '0' + (value % 10);
}

fn write4Digits(dst: []u8, value: u16) void {
    dst[0] = '0' + @as(u8, @intCast((value / 1000) % 10));
    dst[1] = '0' + @as(u8, @intCast((value / 100) % 10));
    dst[2] = '0' + @as(u8, @intCast((value / 10) % 10));
    dst[3] = '0' + @as(u8, @intCast(value % 10));
}

fn parseDigits(slice: []const u8) Error!u16 {
    var acc: u16 = 0;
    for (slice) |ch| {
        if (ch < '0' or ch > '9') return error.InvalidFormat;
        acc = acc * 10 + @as(u16, ch - '0');
    }
    return acc;
}

/// Formats UTC `DateTime` as ISO-8601 `"YYYY-MM-DDTHH:MM:SSZ"`.
pub fn formatIso8601Utc(dt: DateTime, buf: *[20]u8) Error![]const u8 {
    if (!isValidDateTime(dt)) return error.InvalidArg;
    write4Digits(buf[0..4], dt.year);
    buf[4] = '-';
    write2Digits(buf[5..7], dt.month);
    buf[7] = '-';
    write2Digits(buf[8..10], dt.day);
    buf[10] = 'T';
    write2Digits(buf[11..13], dt.hour);
    buf[13] = ':';
    write2Digits(buf[14..16], dt.minute);
    buf[16] = ':';
    write2Digits(buf[17..19], dt.second);
    buf[19] = 'Z';
    return buf[0..20];
}

/// Parses ISO-8601 UTC string `"YYYY-MM-DDTHH:MM:SSZ"` and populates `weekday`.
pub fn parseIso8601Utc(text: []const u8) Error!DateTime {
    if (text.len != 20) return error.InvalidFormat;
    if (text[4] != '-' or text[7] != '-' or text[10] != 'T' or
        text[13] != ':' or text[16] != ':' or text[19] != 'Z')
    {
        return error.InvalidFormat;
    }
    const year = try parseDigits(text[0..4]);
    const month: u8 = @intCast(try parseDigits(text[5..7]));
    const day: u8 = @intCast(try parseDigits(text[8..10]));
    const hour: u8 = @intCast(try parseDigits(text[11..13]));
    const minute: u8 = @intCast(try parseDigits(text[14..16]));
    const second: u8 = @intCast(try parseDigits(text[17..19]));
    var dt = DateTime{
        .year = year,
        .month = month,
        .day = day,
        .hour = hour,
        .minute = minute,
        .second = second,
        .weekday = 0,
    };
    if (!isValidDateTime(dt)) return error.InvalidArg;
    dt.weekday = dayOfWeek(year, month, day);
    return dt;
}

/// Formats `LocalTime` as ISO-8601 with signed offset `"YYYY-MM-DDTHH:MM:SS+HH:MM"`.
pub fn formatIso8601Offset(local: LocalTime, buf: *[25]u8) Error![]const u8 {
    if (!isValidDateTime(local.dt)) return error.InvalidArg;
    write4Digits(buf[0..4], local.dt.year);
    buf[4] = '-';
    write2Digits(buf[5..7], local.dt.month);
    buf[7] = '-';
    write2Digits(buf[8..10], local.dt.day);
    buf[10] = 'T';
    write2Digits(buf[11..13], local.dt.hour);
    buf[13] = ':';
    write2Digits(buf[14..16], local.dt.minute);
    buf[16] = ':';
    write2Digits(buf[17..19], local.dt.second);
    if (local.offset_min < -1439 or local.offset_min > 1439) return error.InvalidArg;
    const abs_min: u16 = @abs(local.offset_min);
    buf[19] = if (local.offset_min < 0) '-' else '+';
    write2Digits(buf[20..22], @intCast(abs_min / 60));
    buf[22] = ':';
    write2Digits(buf[23..25], @intCast(abs_min % 60));
    return buf[0..25];
}

/// Formats E-Ink status bar 24-hour clock `"HH:MM"`.
pub fn formatStatusBar24h(dt: DateTime, buf: *[5]u8) Error![]const u8 {
    if (!isValidDateTime(dt)) return error.InvalidArg;
    write2Digits(buf[0..2], dt.hour);
    buf[2] = ':';
    write2Digits(buf[3..5], dt.minute);
    return buf[0..5];
}

/// Formats E-Ink status bar 12-hour clock `"9:05 AM"` or `"12:30 PM"`.
pub fn formatStatusBar12h(dt: DateTime, buf: *[8]u8) Error![]const u8 {
    if (!isValidDateTime(dt)) return error.InvalidArg;
    const is_pm = dt.hour >= 12;
    const h12: u8 = switch (dt.hour % 12) {
        0 => 12,
        else => |v| v,
    };
    var idx: usize = 0;
    if (h12 >= 10) {
        write2Digits(buf[0..2], h12);
        idx = 2;
    } else {
        buf[0] = '0' + h12;
        idx = 1;
    }
    buf[idx] = ':';
    idx += 1;
    write2Digits(buf[idx .. idx + 2], dt.minute);
    idx += 2;
    buf[idx] = ' ';
    idx += 1;
    buf[idx] = if (is_pm) 'P' else 'A';
    idx += 1;
    buf[idx] = 'M';
    idx += 1;
    return buf[0..idx];
}

const weekday_names = [7][3]u8{
    "Sun".*, "Mon".*, "Tue".*, "Wed".*, "Thu".*, "Fri".*, "Sat".*,
};

const month_names = [12][3]u8{
    "Jan".*, "Feb".*, "Mar".*, "Apr".*, "May".*, "Jun".*,
    "Jul".*, "Aug".*, "Sep".*, "Oct".*, "Nov".*, "Dec".*,
};

/// Formats E-Ink status bar date `"Thu, Dec 24"` or `"Mon, Jan 5"`.
pub fn formatStatusBarDate(dt: DateTime, buf: *[12]u8) Error![]const u8 {
    if (!isValidDateTime(dt)) return error.InvalidArg;
    const dow = dayOfWeek(dt.year, dt.month, dt.day);
    const wd = weekday_names[dow];
    const mn = month_names[dt.month - 1];
    buf[0] = wd[0];
    buf[1] = wd[1];
    buf[2] = wd[2];
    buf[3] = ',';
    buf[4] = ' ';
    buf[5] = mn[0];
    buf[6] = mn[1];
    buf[7] = mn[2];
    buf[8] = ' ';
    if (dt.day >= 10) {
        write2Digits(buf[9..11], dt.day);
        return buf[0..11];
    } else {
        buf[9] = '0' + dt.day;
        return buf[0..10];
    }
}

/// Formats JEITA CP-3451 EXIF 2.32 timestamp `"YYYY:MM:DD HH:MM:SS"`.
pub fn formatExifTimestamp(dt: DateTime, buf: *[19]u8) Error![]const u8 {
    if (!isValidDateTime(dt)) return error.InvalidArg;
    write4Digits(buf[0..4], dt.year);
    buf[4] = ':';
    write2Digits(buf[5..7], dt.month);
    buf[7] = ':';
    write2Digits(buf[8..10], dt.day);
    buf[10] = ' ';
    write2Digits(buf[11..13], dt.hour);
    buf[13] = ':';
    write2Digits(buf[14..16], dt.minute);
    buf[16] = ':';
    write2Digits(buf[17..19], dt.second);
    return buf[0..19];
}

/// Parses EXIF timestamp `"YYYY:MM:DD HH:MM:SS"` and populates `weekday`.
pub fn parseExifTimestamp(text: []const u8) Error!DateTime {
    if (text.len != 19) return error.InvalidFormat;
    if (text[4] != ':' or text[7] != ':' or text[10] != ' ' or
        text[13] != ':' or text[16] != ':')
    {
        return error.InvalidFormat;
    }
    const year = try parseDigits(text[0..4]);
    const month: u8 = @intCast(try parseDigits(text[5..7]));
    const day: u8 = @intCast(try parseDigits(text[8..10]));
    const hour: u8 = @intCast(try parseDigits(text[11..13]));
    const minute: u8 = @intCast(try parseDigits(text[14..16]));
    const second: u8 = @intCast(try parseDigits(text[17..19]));
    var dt = DateTime{
        .year = year,
        .month = month,
        .day = day,
        .hour = hour,
        .minute = minute,
        .second = second,
        .weekday = 0,
    };
    if (!isValidDateTime(dt)) return error.InvalidArg;
    dt.weekday = dayOfWeek(year, month, day);
    return dt;
}

test "calendar UTC <-> Unix epoch covers 1970..2099 leap years and Y2K38" {
    const cases = [_]struct { epoch: i64, iso: []const u8, dow: u8 }{
        .{ .epoch = 0, .iso = "1970-01-01T00:00:00Z", .dow = 4 },
        .{ .epoch = 951_782_400, .iso = "2000-02-29T00:00:00Z", .dow = 2 },
        .{ .epoch = 1_709_164_800, .iso = "2024-02-29T00:00:00Z", .dow = 4 },
        .{ .epoch = 1_798_070_400, .iso = "2026-12-24T00:00:00Z", .dow = 4 },
        .{ .epoch = 2_147_483_647, .iso = "2038-01-19T03:14:07Z", .dow = 2 },
        .{ .epoch = 2_147_483_648, .iso = "2038-01-19T03:14:08Z", .dow = 2 },
        .{ .epoch = max_epoch, .iso = "2099-12-31T23:59:59Z", .dow = 4 },
    };

    for (cases) |c| {
        const dt = try fromUnixSeconds(c.epoch);
        try std.testing.expectEqual(c.dow, dt.weekday);
        var buf: [20]u8 = undefined;
        const formatted = try formatIso8601Utc(dt, &buf);
        try std.testing.expectEqualStrings(c.iso, formatted);

        const parsed = try parseIso8601Utc(c.iso);
        try std.testing.expectEqual(c.epoch, try toUnixSeconds(parsed));
        try std.testing.expectEqual(c.dow, parsed.weekday);
    }

    // Leap-year validation and range bounds.
    try std.testing.expect(isLeapYear(2000));
    try std.testing.expect(isLeapYear(2024));
    try std.testing.expect(!isLeapYear(2026));
    try std.testing.expect(!isLeapYear(2100));
    try std.testing.expectError(error.InvalidArg, parseIso8601Utc("2025-02-29T12:00:00Z"));
    try std.testing.expectError(error.InvalidArg, parseIso8601Utc("2100-01-01T00:00:00Z"));
    try std.testing.expectError(error.OutOfRange, fromUnixSeconds(-1));
    try std.testing.expectError(error.OutOfRange, fromUnixSeconds(max_epoch + 1));
}

test "calendar DST rules handle US Eastern, EU Central, and Southern Hemisphere transitions" {
    // 2026 US Eastern spring-forward: 2nd Sunday of March = 2026-03-08 02:00 EST (07:00 UTC).
    const before_spring = try toUnixSeconds(.{ .year = 2026, .month = 3, .day = 8, .hour = 6, .minute = 59, .second = 59 });
    const at_spring = before_spring + 1;

    const loc_pre = try resolveLocalTime(before_spring, TimezoneRule.us_eastern);
    try std.testing.expect(!loc_pre.is_dst);
    try std.testing.expectEqual(@as(i16, -300), loc_pre.offset_min);
    try std.testing.expectEqual(@as(u8, 1), loc_pre.dt.hour);
    try std.testing.expectEqual(@as(u8, 59), loc_pre.dt.minute);

    const loc_post = try resolveLocalTime(at_spring, TimezoneRule.us_eastern);
    try std.testing.expect(loc_post.is_dst);
    try std.testing.expectEqual(@as(i16, -240), loc_post.offset_min);
    try std.testing.expectEqual(@as(u8, 3), loc_post.dt.hour);
    try std.testing.expectEqual(@as(u8, 0), loc_post.dt.minute);

    // 2026 US Eastern fall-back: 1st Sunday of November = 2026-11-01 02:00 EDT (06:00 UTC).
    const before_fall = try toUnixSeconds(.{ .year = 2026, .month = 11, .day = 1, .hour = 5, .minute = 59, .second = 59 });
    const at_fall = before_fall + 1;

    const fall_pre = try resolveLocalTime(before_fall, TimezoneRule.us_eastern);
    try std.testing.expect(fall_pre.is_dst);
    try std.testing.expectEqual(@as(u8, 1), fall_pre.dt.hour);

    const fall_post = try resolveLocalTime(at_fall, TimezoneRule.us_eastern);
    try std.testing.expect(!fall_post.is_dst);
    try std.testing.expectEqual(@as(i16, -300), fall_post.offset_min);
    try std.testing.expectEqual(@as(u8, 1), fall_post.dt.hour);
    try std.testing.expectEqual(@as(u8, 0), fall_post.dt.minute);

    // 2026 EU Central spring-forward: last Sunday of March = 2026-03-29 02:00 CET (01:00 UTC).
    const eu_at = try toUnixSeconds(.{ .year = 2026, .month = 3, .day = 29, .hour = 1, .minute = 0, .second = 0 });
    const eu_loc = try resolveLocalTime(eu_at, TimezoneRule.eu_central);
    try std.testing.expect(eu_loc.is_dst);
    try std.testing.expectEqual(@as(i16, 120), eu_loc.offset_min);
    try std.testing.expectEqual(@as(u8, 3), eu_loc.dt.hour);

    // Southern Hemisphere (Sydney): January is summer (AEDT UTC+11), July is winter (AEST UTC+10).
    const syd_jan = try resolveLocalTime(
        try toUnixSeconds(.{ .year = 2026, .month = 1, .day = 15, .hour = 0, .minute = 0, .second = 0 }),
        TimezoneRule.au_sydney,
    );
    try std.testing.expect(syd_jan.is_dst);
    try std.testing.expectEqual(@as(i16, 660), syd_jan.offset_min);

    const syd_jul = try resolveLocalTime(
        try toUnixSeconds(.{ .year = 2026, .month = 7, .day = 15, .hour = 0, .minute = 0, .second = 0 }),
        TimezoneRule.au_sydney,
    );
    try std.testing.expect(!syd_jul.is_dst);
    try std.testing.expectEqual(@as(i16, 600), syd_jul.offset_min);
}

test "calendar status bar and EXIF formatters round-trip cleanly" {
    const dt = DateTime{
        .year = 2026,
        .month = 12,
        .day = 24,
        .hour = 9,
        .minute = 5,
        .second = 42,
        .weekday = 4,
    };

    var b24: [5]u8 = undefined;
    try std.testing.expectEqualStrings("09:05", try formatStatusBar24h(dt, &b24));

    var b12: [8]u8 = undefined;
    try std.testing.expectEqualStrings("9:05 AM", try formatStatusBar12h(dt, &b12));

    const midnight = DateTime{ .year = 2026, .month = 1, .day = 5, .hour = 0, .minute = 7, .second = 0 };
    try std.testing.expectEqualStrings("12:07 AM", try formatStatusBar12h(midnight, &b12));

    const afternoon = DateTime{ .year = 2026, .month = 1, .day = 5, .hour = 13, .minute = 45, .second = 0 };
    try std.testing.expectEqualStrings("1:45 PM", try formatStatusBar12h(afternoon, &b12));

    var bdate: [12]u8 = undefined;
    try std.testing.expectEqualStrings("Thu, Dec 24", try formatStatusBarDate(dt, &bdate));
    try std.testing.expectEqualStrings("Mon, Jan 5", try formatStatusBarDate(midnight, &bdate));

    var bexif: [19]u8 = undefined;
    const exif = try formatExifTimestamp(dt, &bexif);
    try std.testing.expectEqualStrings("2026:12:24 09:05:42", exif);
    const parsed_exif = try parseExifTimestamp(exif);
    try std.testing.expectEqual(dt.year, parsed_exif.year);
    try std.testing.expectEqual(dt.second, parsed_exif.second);
    try std.testing.expectEqual(@as(u8, 4), parsed_exif.weekday);

    var boff: [25]u8 = undefined;
    const off_str = try formatIso8601Offset(.{ .dt = dt, .offset_min = -360, .is_dst = false }, &boff);
    try std.testing.expectEqualStrings("2026-12-24T09:05:42-06:00", off_str);
}

test "calendar formatIso8601Offset rejects minInt(i16) and out-of-range offsets cleanly" {
    const dt = DateTime{ .year = 2026, .month = 6, .day = 1, .hour = 12, .minute = 0, .second = 0 };
    var buf: [25]u8 = undefined;
    try std.testing.expectError(Error.InvalidArg, formatIso8601Offset(.{
        .dt = dt,
        .offset_min = std.math.minInt(i16),
        .is_dst = false,
    }, &buf));
    try std.testing.expectError(Error.InvalidArg, formatIso8601Offset(.{
        .dt = dt,
        .offset_min = 1440,
        .is_dst = false,
    }, &buf));
    const ok = try formatIso8601Offset(.{ .dt = dt, .offset_min = -360, .is_dst = false }, &buf);
    try std.testing.expectEqualStrings("2026-06-01T12:00:00-06:00", ok);
}
