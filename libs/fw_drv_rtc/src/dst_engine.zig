//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zero-heap DST rule engine (`US`, `EU`, `AU`, `none`), local wall-clock
//! gap/fold resolver, and extended proleptic Gregorian (1970..2400) calendar
//! helpers covering leap-year, Y2038, and Y2100 boundaries.

const std = @import("std");
const bus = @import("bus.zig");
const calendar = @import("calendar.zig");

pub const Error = bus.Error;
pub const DateTime = calendar.DateTime;
pub const LocalTime = calendar.LocalTime;

/// Extended calendar range supporting Y2100 and 400-year leap cycle tests.
pub const ext_min_year: u16 = 1970;
pub const ext_max_year: u16 = 2400;
/// 2400-12-31T23:59:59Z (Unix epoch seconds).
pub const ext_max_epoch: i64 = 13_599_619_199;

/// Standard annual DST policy profile.
pub const DstProfile = enum(u8) {
    none = 0,
    /// US Energy Policy Act 2005: 2nd Sun Mar 02:00 local -> 1st Sun Nov 02:00 local.
    us = 1,
    /// EU Directive 2000/84/EC: last Sun Mar 01:00 UTC -> last Sun Oct 01:00 UTC.
    eu = 2,
    /// Australia (Southern Hemisphere): 1st Sun Oct 02:00 local -> 1st Sun Apr 03:00 local.
    au = 3,
};

/// Parameterized timezone definition supporting standard/half-hour offsets and DST profiles.
pub const DstZone = struct {
    std_offset_min: i16,
    profile: DstProfile = .none,
    dst_delta_min: i16 = 60,

    pub const utc: DstZone = .{ .std_offset_min = 0, .profile = .none, .dst_delta_min = 0 };
    pub const us_eastern: DstZone = .{ .std_offset_min = -300, .profile = .us };
    pub const us_central: DstZone = .{ .std_offset_min = -360, .profile = .us };
    pub const us_mountain: DstZone = .{ .std_offset_min = -420, .profile = .us };
    pub const us_pacific: DstZone = .{ .std_offset_min = -480, .profile = .us };
    pub const us_arizona: DstZone = .{ .std_offset_min = -420, .profile = .none, .dst_delta_min = 0 };
    pub const eu_london: DstZone = .{ .std_offset_min = 0, .profile = .eu };
    pub const eu_central: DstZone = .{ .std_offset_min = 60, .profile = .eu };
    pub const eu_eastern: DstZone = .{ .std_offset_min = 120, .profile = .eu };
    pub const au_sydney: DstZone = .{ .std_offset_min = 600, .profile = .au };
    pub const au_adelaide: DstZone = .{ .std_offset_min = 570, .profile = .au };
    pub const au_perth: DstZone = .{ .std_offset_min = 480, .profile = .none, .dst_delta_min = 0 };
    pub const asia_tokyo: DstZone = .{ .std_offset_min = 540, .profile = .none, .dst_delta_min = 0 };

    pub fn validate(self: DstZone) Error!void {
        if (self.std_offset_min < -720 or self.std_offset_min > 840) return error.InvalidArg;
        if (self.profile == .none) {
            if (self.dst_delta_min < 0 or self.dst_delta_min > 120) return error.InvalidArg;
            return;
        }
        if (self.dst_delta_min <= 0 or self.dst_delta_min > 120) return error.InvalidArg;
        const dst_off = @as(i32, self.std_offset_min) + @as(i32, self.dst_delta_min);
        if (dst_off < -720 or dst_off > 900) return error.InvalidArg;
    }

    pub fn dstOffsetMin(self: DstZone) i16 {
        if (self.profile == .none) return self.std_offset_min;
        return self.std_offset_min +| self.dst_delta_min;
    }
};

/// Annual UTC transition instants for a given calendar year.
pub const YearTransitions = struct {
    /// UTC epoch when clocks spring forward (STD -> DST).
    spring_forward_utc: i64,
    /// UTC epoch when clocks fall back (DST -> STD).
    fall_back_utc: i64,
};

/// Full resolved local time including upcoming DST boundary and local day index.
pub const ResolvedLocal = struct {
    dt: DateTime,
    offset_min: i16,
    is_dst: bool,
    /// Floor-divided local days since 1970-01-01 (used for daily reading streak tracking).
    local_day_index: u32,
    next_transition_utc: ?i64,
    seconds_until_transition: ?u64,

    pub fn asLocalTime(self: ResolvedLocal) LocalTime {
        return .{
            .dt = self.dt,
            .offset_min = self.offset_min,
            .is_dst = self.is_dst,
        };
    }
};

/// Result of converting a local wall-clock timestamp back into UTC.
pub const WallClockMapping = union(enum) {
    /// Unambiguous local wall clock -> exact UTC epoch + DST state.
    unique: struct {
        epoch_utc: i64,
        offset_min: i16,
        is_dst: bool,
    },
    /// Spring-forward gap (wall clock never occurred); `shifted_utc` is the
    /// forward-adjusted instant after the jump.
    nonexistent: struct {
        shifted_utc: i64,
        gap_start_utc: i64,
        gap_minutes: i16,
    },
    /// Fall-back fold (wall clock occurred twice: first in DST, second in STD).
    ambiguous: struct {
        first_utc: i64,
        second_utc: i64,
        first_offset_min: i16,
        second_offset_min: i16,
    },
};

fn daysFromCivil(year: u16, month: u8, day: u8) i64 {
    var y: i64 = @intCast(year);
    const m: i64 = @intCast(month);
    const d: i64 = @intCast(day);
    if (m <= 2) y -= 1;
    const era: i64 = @divFloor(y, 400);
    const yoe: i64 = y - era * 400;
    const mp: i64 = m + (if (m > 2) @as(i64, -3) else @as(i64, 9));
    const doy: i64 = @divFloor(153 * mp + 2, 5) + d - 1;
    const doe: i64 = yoe * 365 + @divFloor(yoe, 4) - @divFloor(yoe, 100) + doy;
    return era * 146_097 + doe - 719_468;
}

fn civilFromDays(days_since_epoch: i64) struct { year: u16, month: u8, day: u8 } {
    const z: i64 = days_since_epoch + 719_468;
    const era: i64 = @divFloor(z, 146_097);
    const doe: i64 = z - era * 146_097;
    const yoe: i64 = @divFloor(
        doe - @divFloor(doe, 1_460) + @divFloor(doe, 36_524) - @divFloor(doe, 146_096),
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

/// Validates a `DateTime` in the extended `1970..2400` Gregorian range.
pub fn isValidExtendedDateTime(dt: DateTime) bool {
    if (dt.year < ext_min_year or dt.year > ext_max_year) return false;
    if (dt.month < 1 or dt.month > 12) return false;
    const max_d = calendar.daysInMonth(dt.year, dt.month);
    if (dt.day < 1 or dt.day > max_d) return false;
    if (dt.hour > 23 or dt.minute > 59 or dt.second > 59) return false;
    if (dt.weekday > 6) return false;
    return true;
}

/// Converts a UTC `DateTime` (`1970..2400`) into Unix epoch seconds.
pub fn toUnixSecondsExtended(dt: DateTime) Error!i64 {
    if (!isValidExtendedDateTime(dt)) return error.InvalidArg;
    const days = daysFromCivil(dt.year, dt.month, dt.day);
    return days * calendar.seconds_per_day +
        @as(i64, dt.hour) * calendar.seconds_per_hour +
        @as(i64, dt.minute) * calendar.seconds_per_minute +
        @as(i64, dt.second);
}

/// Converts Unix epoch seconds (`1970-01-01T00:00:00Z..2400-12-31T23:59:59Z`) to UTC `DateTime`.
pub fn fromUnixSecondsExtended(epoch: i64) Error!DateTime {
    if (epoch < 0 or epoch > ext_max_epoch) return error.OutOfRange;
    const days = @divFloor(epoch, calendar.seconds_per_day);
    const rem = @mod(epoch, calendar.seconds_per_day);
    const civil = civilFromDays(days);
    const dow: u8 = @intCast(@mod(days + 4, 7));
    return .{
        .year = civil.year,
        .month = civil.month,
        .day = civil.day,
        .hour = @intCast(@divFloor(rem, calendar.seconds_per_hour)),
        .minute = @intCast(@divFloor(@mod(rem, calendar.seconds_per_hour), calendar.seconds_per_minute)),
        .second = @intCast(@mod(rem, calendar.seconds_per_minute)),
        .weekday = dow,
    };
}

fn nthSundayOfMonth(year: u16, month: u8, nth: i8) u8 {
    const dim = calendar.daysInMonth(year, month);
    if (nth > 0) {
        const first_dow = calendar.dayOfWeek(year, month, 1);
        const delta: u8 = (7 - first_dow) % 7;
        return 1 + delta + (@as(u8, @intCast(nth)) - 1) * 7;
    }
    const last_dow = calendar.dayOfWeek(year, month, dim);
    return dim - last_dow;
}

/// Computes exact UTC transition timestamps for `year` under `zone`.
/// Returns `null` when `zone.profile == .none`.
pub fn transitionsForYear(year: u16, zone: DstZone) Error!?YearTransitions {
    try zone.validate();
    if (year < ext_min_year or year > ext_max_year) return error.OutOfRange;
    if (zone.profile == .none) return null;

    const std_off_sec = @as(i64, zone.std_offset_min) * calendar.seconds_per_minute;
    const dst_off_sec = @as(i64, zone.dstOffsetMin()) * calendar.seconds_per_minute;

    return switch (zone.profile) {
        .none => null,
        .us => .{
            .spring_forward_utc = (try toUnixSecondsExtended(.{
                .year = year,
                .month = 3,
                .day = nthSundayOfMonth(year, 3, 2),
                .hour = 2,
            })) - std_off_sec,
            .fall_back_utc = (try toUnixSecondsExtended(.{
                .year = year,
                .month = 11,
                .day = nthSundayOfMonth(year, 11, 1),
                .hour = 2,
            })) - dst_off_sec,
        },
        .eu => .{
            // EU transitions happen simultaneously at 01:00 UTC across all EU zones.
            .spring_forward_utc = try toUnixSecondsExtended(.{
                .year = year,
                .month = 3,
                .day = nthSundayOfMonth(year, 3, -1),
                .hour = 1,
            }),
            .fall_back_utc = try toUnixSecondsExtended(.{
                .year = year,
                .month = 10,
                .day = nthSundayOfMonth(year, 10, -1),
                .hour = 1,
            }),
        },
        .au => .{
            // Southern Hemisphere: spring forward 1st Sun Oct 02:00 AEST, fall back 1st Sun Apr 03:00 AEDT.
            .spring_forward_utc = (try toUnixSecondsExtended(.{
                .year = year,
                .month = 10,
                .day = nthSundayOfMonth(year, 10, 1),
                .hour = 2,
            })) - std_off_sec,
            .fall_back_utc = (try toUnixSecondsExtended(.{
                .year = year,
                .month = 4,
                .day = nthSundayOfMonth(year, 4, 1),
                .hour = 3,
            })) - dst_off_sec,
        },
    };
}

/// Evaluates whether `epoch_utc` is in DST under `zone`, returning the next transition UTC instant.
pub fn resolveUtc(epoch_utc: i64, zone: DstZone) Error!ResolvedLocal {
    try zone.validate();
    if (epoch_utc < 0 or epoch_utc > ext_max_epoch) return error.OutOfRange;

    const utc_dt = try fromUnixSecondsExtended(epoch_utc);
    var is_dst = false;
    var next_trans: ?i64 = null;

    if (try transitionsForYear(utc_dt.year, zone)) |tr| {
        if (tr.spring_forward_utc < tr.fall_back_utc) {
            if (epoch_utc < tr.spring_forward_utc) {
                is_dst = false;
                next_trans = tr.spring_forward_utc;
            } else if (epoch_utc < tr.fall_back_utc) {
                is_dst = true;
                next_trans = tr.fall_back_utc;
            } else {
                is_dst = false;
                if (utc_dt.year < ext_max_year) {
                    if (try transitionsForYear(utc_dt.year + 1, zone)) |next_yr| {
                        next_trans = next_yr.spring_forward_utc;
                    }
                }
            }
        } else {
            if (epoch_utc < tr.fall_back_utc) {
                is_dst = true;
                next_trans = tr.fall_back_utc;
            } else if (epoch_utc < tr.spring_forward_utc) {
                is_dst = false;
                next_trans = tr.spring_forward_utc;
            } else {
                is_dst = true;
                if (utc_dt.year < ext_max_year) {
                    if (try transitionsForYear(utc_dt.year + 1, zone)) |next_yr| {
                        next_trans = next_yr.fall_back_utc;
                    }
                }
            }
        }
    }

    const offset_min: i16 = if (is_dst) zone.dstOffsetMin() else zone.std_offset_min;
    const local_epoch = epoch_utc + @as(i64, offset_min) * calendar.seconds_per_minute;
    const local_dt = try fromUnixSecondsExtended(local_epoch);
    const local_day_index: u32 = @intCast(@divFloor(local_epoch, calendar.seconds_per_day));
    const secs_until: ?u64 = if (next_trans) |nt| @intCast(nt - epoch_utc) else null;

    return .{
        .dt = local_dt,
        .offset_min = offset_min,
        .is_dst = is_dst,
        .local_day_index = local_day_index,
        .next_transition_utc = next_trans,
        .seconds_until_transition = secs_until,
    };
}

/// Resolves a local wall-clock `DateTime` into UTC, classifying unique,
/// nonexistent (spring-forward gap), and ambiguous (fall-back fold) instants.
pub fn resolveLocalWallClock(local_dt: DateTime, zone: DstZone) Error!WallClockMapping {
    try zone.validate();
    const local_naive = try toUnixSecondsExtended(local_dt);
    const std_off_min = zone.std_offset_min;
    const dst_off_min = zone.dstOffsetMin();

    const cand_std = local_naive - @as(i64, std_off_min) * calendar.seconds_per_minute;
    if (zone.profile == .none) {
        if (cand_std < 0 or cand_std > ext_max_epoch) return error.OutOfRange;
        return .{ .unique = .{
            .epoch_utc = cand_std,
            .offset_min = std_off_min,
            .is_dst = false,
        } };
    }

    const cand_dst = local_naive - @as(i64, dst_off_min) * calendar.seconds_per_minute;
    const dst_valid = if (cand_dst >= 0 and cand_dst <= ext_max_epoch) blk: {
        const r = try resolveUtc(cand_dst, zone);
        break :blk r.is_dst and r.offset_min == dst_off_min;
    } else false;

    const std_valid = if (cand_std >= 0 and cand_std <= ext_max_epoch) blk: {
        const r = try resolveUtc(cand_std, zone);
        break :blk !r.is_dst and r.offset_min == std_off_min;
    } else false;

    if (dst_valid and std_valid) {
        return .{ .ambiguous = .{
            .first_utc = cand_dst,
            .second_utc = cand_std,
            .first_offset_min = dst_off_min,
            .second_offset_min = std_off_min,
        } };
    }
    if (dst_valid) {
        return .{ .unique = .{
            .epoch_utc = cand_dst,
            .offset_min = dst_off_min,
            .is_dst = true,
        } };
    }
    if (std_valid) {
        return .{ .unique = .{
            .epoch_utc = cand_std,
            .offset_min = std_off_min,
            .is_dst = false,
        } };
    }

    const tr = (try transitionsForYear(local_dt.year, zone)).?;
    return .{ .nonexistent = .{
        .shifted_utc = cand_std,
        .gap_start_utc = tr.spring_forward_utc,
        .gap_minutes = zone.dst_delta_min,
    } };
}

test "DST rule engine covers US, EU 01:00 UTC simultaneous, AU half-hour, and none profiles" {
    const us_pre = try toUnixSecondsExtended(.{ .year = 2026, .month = 3, .day = 8, .hour = 9, .minute = 59, .second = 59 });
    const us_r0 = try resolveUtc(us_pre, DstZone.us_pacific);
    try std.testing.expect(!us_r0.is_dst);
    try std.testing.expectEqual(@as(i16, -480), us_r0.offset_min);
    try std.testing.expectEqual(@as(?u64, 1), us_r0.seconds_until_transition);

    const us_r1 = try resolveUtc(us_pre + 1, DstZone.us_pacific);
    try std.testing.expect(us_r1.is_dst);
    try std.testing.expectEqual(@as(i16, -420), us_r1.offset_min);
    try std.testing.expectEqual(@as(u8, 3), us_r1.dt.hour);

    const eu_switch = try toUnixSecondsExtended(.{ .year = 2026, .month = 3, .day = 29, .hour = 1, .minute = 0, .second = 0 });
    for ([_]struct { z: DstZone, pre_h: u8, post_h: u8 }{
        .{ .z = DstZone.eu_london, .pre_h = 0, .post_h = 2 },
        .{ .z = DstZone.eu_central, .pre_h = 1, .post_h = 3 },
        .{ .z = DstZone.eu_eastern, .pre_h = 2, .post_h = 4 },
    }) |case| {
        const before = try resolveUtc(eu_switch - 1, case.z);
        const after = try resolveUtc(eu_switch, case.z);
        try std.testing.expect(!before.is_dst);
        try std.testing.expect(after.is_dst);
        try std.testing.expectEqual(case.pre_h, before.dt.hour);
        try std.testing.expectEqual(case.post_h, after.dt.hour);
    }

    const au_fall = try toUnixSecondsExtended(.{ .year = 2026, .month = 4, .day = 4, .hour = 16, .minute = 30, .second = 0 });
    const au_pre = try resolveUtc(au_fall - 1, DstZone.au_adelaide);
    const au_post = try resolveUtc(au_fall, DstZone.au_adelaide);
    try std.testing.expect(au_pre.is_dst);
    try std.testing.expectEqual(@as(i16, 630), au_pre.offset_min);
    try std.testing.expect(!au_post.is_dst);
    try std.testing.expectEqual(@as(i16, 570), au_post.offset_min);
    try std.testing.expectEqual(@as(u8, 2), au_post.dt.hour);
    try std.testing.expectEqual(@as(u8, 0), au_post.dt.minute);

    const az = try resolveUtc(us_pre + 86400, DstZone.us_arizona);
    try std.testing.expect(!az.is_dst);
    try std.testing.expectEqual(@as(i16, -420), az.offset_min);
    try std.testing.expectEqual(@as(?i64, null), az.next_transition_utc);
}

test "DST wall-clock resolver detects spring-forward gap and fall-back ambiguous fold" {
    const gap = try resolveLocalWallClock(.{
        .year = 2026,
        .month = 3,
        .day = 8,
        .hour = 2,
        .minute = 30,
    }, DstZone.us_eastern);
    switch (gap) {
        .nonexistent => |g| {
            try std.testing.expectEqual(@as(i16, 60), g.gap_minutes);
            const resolved = try resolveUtc(g.shifted_utc, DstZone.us_eastern);
            try std.testing.expect(resolved.is_dst);
            try std.testing.expectEqual(@as(u8, 3), resolved.dt.hour);
            try std.testing.expectEqual(@as(u8, 30), resolved.dt.minute);
        },
        else => return error.TestUnexpectedResult,
    }

    const fold = try resolveLocalWallClock(.{
        .year = 2026,
        .month = 11,
        .day = 1,
        .hour = 1,
        .minute = 30,
    }, DstZone.us_eastern);
    switch (fold) {
        .ambiguous => |a| {
            try std.testing.expectEqual(@as(i16, -240), a.first_offset_min);
            try std.testing.expectEqual(@as(i16, -300), a.second_offset_min);
            try std.testing.expectEqual(@as(i64, 3_600), a.second_utc - a.first_utc);
        },
        else => return error.TestUnexpectedResult,
    }
}

test "leap-year, Y2038 signed-32 rollover, and Y2100 non-leap century boundaries" {
    try std.testing.expect(calendar.isLeapYear(2000));
    try std.testing.expect(calendar.isLeapYear(2024));
    try std.testing.expect(!calendar.isLeapYear(2026));
    try std.testing.expect(calendar.isLeapYear(2096));
    try std.testing.expect(!calendar.isLeapYear(2100));
    try std.testing.expect(calendar.isLeapYear(2104));
    try std.testing.expect(calendar.isLeapYear(2400));
    try std.testing.expectEqual(@as(u8, 28), calendar.daysInMonth(2100, 2));
    try std.testing.expectEqual(@as(u8, 29), calendar.daysInMonth(2400, 2));

    const y2038_max: i64 = 2_147_483_647;
    const pre38 = try fromUnixSecondsExtended(y2038_max);
    const post38 = try fromUnixSecondsExtended(y2038_max + 1);
    try std.testing.expectEqual(@as(u16, 2038), pre38.year);
    try std.testing.expectEqual(@as(u8, 19), pre38.day);
    try std.testing.expectEqual(@as(u8, 7), pre38.second);
    try std.testing.expectEqual(@as(u8, 2), pre38.weekday);
    try std.testing.expectEqual(@as(u8, 8), post38.second);
    try std.testing.expectEqual(y2038_max + 1, try toUnixSecondsExtended(post38));

    const tr2038 = (try transitionsForYear(2038, DstZone.us_eastern)).?;
    const sp2038 = try fromUnixSecondsExtended(tr2038.spring_forward_utc);
    try std.testing.expectEqual(@as(u8, 3), sp2038.month);
    try std.testing.expectEqual(@as(u8, 14), sp2038.day);
    try std.testing.expectEqual(@as(u8, 7), sp2038.hour);

    const end_2099 = try toUnixSecondsExtended(.{ .year = 2099, .month = 12, .day = 31, .hour = 23, .minute = 59, .second = 59 });
    try std.testing.expectEqual(calendar.max_epoch, end_2099);
    const start_2100 = try fromUnixSecondsExtended(end_2099 + 1);
    try std.testing.expectEqual(@as(u16, 2100), start_2100.year);
    try std.testing.expectEqual(@as(u8, 1), start_2100.month);
    try std.testing.expectEqual(@as(u8, 1), start_2100.day);
    try std.testing.expectEqual(@as(u8, 5), start_2100.weekday);

    const feb28_2100 = try toUnixSecondsExtended(.{ .year = 2100, .month = 2, .day = 28, .hour = 23, .minute = 59, .second = 59 });
    const mar01_2100 = try fromUnixSecondsExtended(feb28_2100 + 1);
    try std.testing.expectEqual(@as(u8, 3), mar01_2100.month);
    try std.testing.expectEqual(@as(u8, 1), mar01_2100.day);
    try std.testing.expectEqual(@as(u8, 1), mar01_2100.weekday);
    try std.testing.expectError(error.InvalidArg, toUnixSecondsExtended(.{ .year = 2100, .month = 2, .day = 29 }));
}

test "DstZone validation, dstOffsetMin saturation, and extended epoch range guards" {
    const bad_std = DstZone{ .std_offset_min = 900, .profile = .none };
    try std.testing.expectError(error.InvalidArg, bad_std.validate());
    const bad_delta = DstZone{ .std_offset_min = 0, .profile = .us, .dst_delta_min = 0 };
    try std.testing.expectError(error.InvalidArg, bad_delta.validate());
    const sat = DstZone{ .std_offset_min = std.math.maxInt(i16), .profile = .us, .dst_delta_min = 60 };
    try std.testing.expectEqual(std.math.maxInt(i16), sat.dstOffsetMin());
    try std.testing.expectError(error.OutOfRange, fromUnixSecondsExtended(-1));
    try std.testing.expectError(error.OutOfRange, fromUnixSecondsExtended(ext_max_epoch + 1));
}
