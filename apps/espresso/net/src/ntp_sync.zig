//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! NTP -> `VBATT` RTC synchronization and zero-heap POSIX TZ/DST engine built
//! on `ra8_tcpip.sntp`. Packs a CRC32-protected MRAM record so scheduled wakes
//! survive Wi-Fi outages and power loss across DST transitions.

const std = @import("std");
const tcpip = @import("ra8_tcpip");
const sntp = tcpip.sntp;
const state = @import("state.zig");

pub const min_plausible_epoch_utc: i64 = 1_735_689_600; // 2025-01-01T00:00:00Z
pub const max_plausible_epoch_utc: i64 = 4_102_444_800; // 2100-01-01T00:00:00Z
pub const max_acceptable_rtt_ms: i64 = 2_000;
pub const mram_record_magic: u32 = 0x4552_5443; // "ERTC"
pub const mram_record_version: u16 = 1;

pub const TzError = error{
    InvalidTz,
};

pub const SyncError = error{
    InvalidStratum,
    ExcessiveDelay,
    ImplausibleTime,
    ProtocolError,
};

pub const DstRule = struct {
    month: u8, // 1..12
    week: u8, // 1..5 (5 = last occurrence in month)
    weekday: u8, // 0=Sun..6=Sat
    transition_hour: u8 = 2, // local wall-clock hour (0..23)
    transition_min: u8 = 0,
};

/// Parsed POSIX TZ rule (e.g. `EST5EDT,M3.2.0,M11.1.0`, `CET-1CEST,M3.5.0,M10.5.0/3`, `UTC0`).
/// Note: In POSIX TZ syntax, positive offset is WEST of UTC (`EST5` => UTC-5h = `-300` min).
pub const PosixTz = struct {
    std_offset_min: i16 = 0, // UTC + std_offset_min = standard local time
    dst_offset_min: i16 = 0, // UTC + dst_offset_min = DST local time
    has_dst: bool = false,
    dst_start: DstRule = .{ .month = 3, .week = 2, .weekday = 0, .transition_hour = 2 },
    dst_end: DstRule = .{ .month = 11, .week = 1, .weekday = 0, .transition_hour = 2 },

    pub fn parse(spec: []const u8) TzError!PosixTz {
        if (spec.len < 3) return error.InvalidTz;
        var pos: usize = 0;

        // 1) STD name (letters)
        const std_start = pos;
        while (pos < spec.len and std.ascii.isAlphabetic(spec[pos])) pos += 1;
        if (pos - std_start < 3) return error.InvalidTz;

        // 2) STD offset (POSIX sign is inverted vs ISO-8601)
        const std_posix_min = try parsePosixOffset(spec, &pos);
        var out: PosixTz = .{
            .std_offset_min = -std_posix_min,
            .dst_offset_min = -std_posix_min,
            .has_dst = false,
        };
        if (pos == spec.len) return out;

        // 3) Optional DST name
        const dst_start = pos;
        while (pos < spec.len and std.ascii.isAlphabetic(spec[pos])) pos += 1;
        if (pos - dst_start < 3) return error.InvalidTz;
        out.has_dst = true;

        // Optional explicit DST offset; defaults to std + 60 min
        if (pos < spec.len and spec[pos] != ',') {
            const dst_posix_min = try parsePosixOffset(spec, &pos);
            out.dst_offset_min = -dst_posix_min;
        } else {
            out.dst_offset_min = out.std_offset_min + 60;
        }

        if (pos == spec.len) return out;
        if (spec[pos] != ',') return error.InvalidTz;
        pos += 1;

        out.dst_start = try parseMRule(spec, &pos);
        if (pos >= spec.len or spec[pos] != ',') return error.InvalidTz;
        pos += 1;
        out.dst_end = try parseMRule(spec, &pos);
        if (pos != spec.len) return error.InvalidTz;
        return out;
    }

    pub fn offsetMinutesAtUtc(self: PosixTz, epoch_utc: i64) i16 {
        if (!self.has_dst) return self.std_offset_min;
        const dt = epochToDateTime(epoch_utc);
        const start_utc = ruleToUtcEpoch(dt.year, self.dst_start, self.std_offset_min);
        const end_utc = ruleToUtcEpoch(dt.year, self.dst_end, self.dst_offset_min);
        const in_dst = if (start_utc < end_utc)
            (epoch_utc >= start_utc and epoch_utc < end_utc)
        else
            // Southern hemisphere (e.g. Australia): DST spans New Year
            (epoch_utc >= start_utc or epoch_utc < end_utc);
        return if (in_dst) self.dst_offset_min else self.std_offset_min;
    }

    pub fn utcToLocal(self: PosixTz, epoch_utc: i64) DateTime {
        const off_min = self.offsetMinutesAtUtc(epoch_utc);
        return epochToDateTime(epoch_utc + @as(i64, off_min) * 60);
    }
};

pub const DateTime = struct {
    year: u16,
    month: u8, // 1..12
    day: u8, // 1..31
    weekday: u8, // 0=Sun..6=Sat
    hour: u8, // 0..23
    minute: u8, // 0..59
    second: u8, // 0..59
};

pub fn isLeapYear(year: u16) bool {
    return (year % 4 == 0 and year % 100 != 0) or (year % 400 == 0);
}

pub fn daysInMonth(year: u16, month: u8) u8 {
    return switch (month) {
        1, 3, 5, 7, 8, 10, 12 => 31,
        4, 6, 9, 11 => 30,
        2 => if (isLeapYear(year)) 29 else 28,
        else => 30,
    };
}

/// Howard Hinnant's civil-from-days proleptic Gregorian algorithm.
pub fn epochToDateTime(epoch: i64) DateTime {
    const days = @divFloor(epoch, 86_400);
    const rem = @mod(epoch, 86_400);
    const z = days + 719_468;
    const era = @divFloor(if (z >= 0) z else z - 146_096, 146_097);
    const doe: u32 = @intCast(z - era * 146_097);
    const yoe: u32 = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    const y: i64 = @as(i64, yoe) + era * 400;
    const doy: u32 = doe - (365 * yoe + yoe / 4 - yoe / 100);
    const mp: u32 = (5 * doy + 2) / 153;
    const d: u8 = @intCast(doy - (153 * mp + 2) / 5 + 1);
    const m: u8 = @intCast(if (mp < 10) mp + 3 else mp - 9);
    const year: u16 = @intCast(y + @as(i64, @intFromBool(m <= 2)));
    const wday: u8 = @intCast(@mod(days + 4, 7)); // 1970-01-01 was Thursday (4)
    return .{
        .year = year,
        .month = m,
        .day = d,
        .weekday = wday,
        .hour = @intCast(@divTrunc(rem, 3600)),
        .minute = @intCast(@divTrunc(@mod(rem, 3600), 60)),
        .second = @intCast(@mod(rem, 60)),
    };
}

pub fn dateTimeToEpoch(dt: DateTime) i64 {
    const y: i64 = @as(i64, dt.year) - @as(i64, @intFromBool(dt.month <= 2));
    const era = @divFloor(if (y >= 0) y else y - 399, 400);
    const yoe: i64 = y - era * 400;
    const m_adj: i64 = if (dt.month > 2) @as(i64, dt.month) - 3 else @as(i64, dt.month) + 9;
    const doy: i64 = @divTrunc(153 * m_adj + 2, 5) + dt.day - 1;
    const doe: i64 = yoe * 365 + @divTrunc(yoe, 4) - @divTrunc(yoe, 100) + doy;
    const days = era * 146_097 + doe - 719_468;
    return days * 86_400 + @as(i64, dt.hour) * 3600 + @as(i64, dt.minute) * 60 + dt.second;
}

/// Compute the next scheduled wake UTC epoch (searching forward up to 14 days
/// so skip-next-wake and DST spring-forward/fall-back transitions are handled).
pub fn computeNextWakeUtc(
    now_utc: i64,
    schedule: *const [7]state.ScheduleDay,
    vacation_mode: bool,
    skip_next_wake: bool,
    tz: PosixTz,
) ?i64 {
    if (vacation_mode) return null;
    var any_enabled = false;
    for (schedule) |d| {
        if (d.enabled != 0) any_enabled = true;
    }
    if (!any_enabled) return null;

    var skipped = !skip_next_wake;
    // Step day by day in local calendar dates from today..today+14.
    const local_now = tz.utcToLocal(now_utc);
    const today_noon_utc = dateTimeToEpoch(.{
        .year = local_now.year,
        .month = local_now.month,
        .day = local_now.day,
        .weekday = local_now.weekday,
        .hour = 12,
        .minute = 0,
        .second = 0,
    });

    var day_off: i64 = 0;
    while (day_off <= 14) : (day_off += 1) {
        const probe = epochToDateTime(today_noon_utc + day_off * 86_400);
        const cfg = schedule[probe.weekday];
        if (cfg.enabled == 0 or !cfg.isValid()) continue;

        const wall_epoch = dateTimeToEpoch(.{
            .year = probe.year,
            .month = probe.month,
            .day = probe.day,
            .weekday = probe.weekday,
            .hour = cfg.hour,
            .minute = cfg.minute,
            .second = 0,
        });
        // Two-pass local -> UTC convergence handles DST boundary cleanly.
        const off1 = tz.offsetMinutesAtUtc(wall_epoch - @as(i64, tz.std_offset_min) * 60);
        const cand_utc = wall_epoch - @as(i64, off1) * 60;
        if (cand_utc <= now_utc) continue;

        if (!skipped) {
            skipped = true;
            continue;
        }
        return cand_utc;
    }
    return null;
}

/// MRAM-persisted RTC + POSIX TZ + Wake Schedule record written for M33 `VBATT` RTC
/// so scheduled wakes survive Wi-Fi outages and power loss.
pub const MramRtcSyncRecord = extern struct {
    magic: u32 = mram_record_magic,
    version: u16 = mram_record_version,
    tz_len: u8 = 0,
    flags: u8 = 0, // bit 0 = vacation_mode, bit 1 = skip_next_wake
    last_sync_utc: i64 = 0,
    next_wake_utc: i64 = 0,
    std_offset_min: i16 = 0,
    dst_offset_min: i16 = 0,
    schedule: [7]state.ScheduleDay = @splat(.{}),
    tz_spec: [state.max_tz_len]u8 = @splat(0),
    reserved_pad: u32 = 0,
    crc32: u32 = 0,

    comptime {
        std.debug.assert(@offsetOf(MramRtcSyncRecord, "crc32") + @sizeOf(u32) == @sizeOf(MramRtcSyncRecord));
    }

    pub fn pack(st: *const state.EspressoNetState, tz: PosixTz, now_utc: i64) MramRtcSyncRecord {
        var rec: MramRtcSyncRecord = .{
            .tz_len = st.tz_len,
            .flags = (@as(u8, @intFromBool(st.vacation_mode))) |
                (@as(u8, @intFromBool(st.skip_next_wake)) << 1),
            .last_sync_utc = now_utc,
            .next_wake_utc = computeNextWakeUtc(
                now_utc,
                &st.schedule,
                st.vacation_mode,
                st.skip_next_wake,
                tz,
            ) orelse 0,
            .std_offset_min = tz.std_offset_min,
            .dst_offset_min = tz.dst_offset_min,
            .schedule = st.schedule,
            .tz_spec = st.tz_buf,
        };
        rec.crc32 = rec.computeCrc32();
        return rec;
    }

    pub fn computeCrc32(self: *const MramRtcSyncRecord) u32 {
        const bytes = std.mem.asBytes(self);
        return std.hash.Crc32.hash(bytes[0..@offsetOf(MramRtcSyncRecord, "crc32")]);
    }

    pub fn isValid(self: *const MramRtcSyncRecord) bool {
        if (self.magic != mram_record_magic or self.version != mram_record_version) return false;
        if (self.tz_len == 0 or self.tz_len > state.max_tz_len) return false;
        return self.crc32 == self.computeCrc32();
    }
};

/// SNTP client wrapper with stratum/RTT/plausibility guards and MRAM sync record emitter.
pub const NtpRtcSync = struct {
    client: sntp.SntpClient = .{},
    tz: PosixTz = .{},
    last_sync_utc: i64 = 0,
    sync_count: u32 = 0,
    rejected_count: u32 = 0,

    pub fn init(tz_spec: []const u8) TzError!NtpRtcSync {
        return .{ .tz = try PosixTz.parse(tz_spec) };
    }

    pub fn buildRequest(self: *NtpRtcSync, out: []u8, local_unix_ms: i64) !usize {
        return self.client.buildRequest(out, local_unix_ms);
    }

    pub fn applyResponse(
        self: *NtpRtcSync,
        packet_bytes: []const u8,
        rx_local_unix_ms: i64,
        st: *state.EspressoNetState,
    ) SyncError!MramRtcSyncRecord {
        const sample = self.client.handleResponse(packet_bytes, rx_local_unix_ms) catch |err| {
            self.rejected_count +%= 1;
            if (err == error.ConnectionRefused) return error.InvalidStratum;
            return error.ProtocolError;
        };
        if (sample.stratum == 0 or sample.stratum >= 16) {
            self.rejected_count +%= 1;
            return error.InvalidStratum;
        }
        if (sample.delay_ms < 0 or sample.delay_ms > max_acceptable_rtt_ms) {
            self.rejected_count +%= 1;
            return error.ExcessiveDelay;
        }
        const corrected_s = @divFloor(self.client.correctedUnixMs(rx_local_unix_ms), 1000);
        if (corrected_s < min_plausible_epoch_utc or corrected_s > max_plausible_epoch_utc) {
            self.rejected_count +%= 1;
            return error.ImplausibleTime;
        }
        self.last_sync_utc = corrected_s;
        self.sync_count +%= 1;
        _ = st.enqueueCommand(.{ .sync_rtc_utc = corrected_s });
        return MramRtcSyncRecord.pack(st, self.tz, corrected_s);
    }
};

fn parsePosixOffset(spec: []const u8, pos: *usize) TzError!i16 {
    var sign: i16 = 1;
    if (pos.* < spec.len and (spec[pos.*] == '+' or spec[pos.*] == '-')) {
        if (spec[pos.*] == '-') sign = -1;
        pos.* += 1;
    }
    const hours = try parseSmallUint(spec, pos, 23);
    var mins: u16 = 0;
    if (pos.* < spec.len and spec[pos.*] == ':') {
        pos.* += 1;
        mins = try parseSmallUint(spec, pos, 59);
    }
    const total: i16 = @intCast(hours * 60 + mins);
    return sign * total;
}

fn parseMRule(spec: []const u8, pos: *usize) TzError!DstRule {
    if (pos.* >= spec.len or spec[pos.*] != 'M') return error.InvalidTz;
    pos.* += 1;
    const month = try parseSmallUint(spec, pos, 12);
    if (month < 1 or pos.* >= spec.len or spec[pos.*] != '.') return error.InvalidTz;
    pos.* += 1;
    const week = try parseSmallUint(spec, pos, 5);
    if (week < 1 or pos.* >= spec.len or spec[pos.*] != '.') return error.InvalidTz;
    pos.* += 1;
    const dow = try parseSmallUint(spec, pos, 6);

    var hour: u16 = 2;
    var min: u16 = 0;
    if (pos.* < spec.len and spec[pos.*] == '/') {
        pos.* += 1;
        hour = try parseSmallUint(spec, pos, 23);
        if (pos.* < spec.len and spec[pos.*] == ':') {
            pos.* += 1;
            min = try parseSmallUint(spec, pos, 59);
        }
    }
    return .{
        .month = @intCast(month),
        .week = @intCast(week),
        .weekday = @intCast(dow),
        .transition_hour = @intCast(hour),
        .transition_min = @intCast(min),
    };
}

fn parseSmallUint(spec: []const u8, pos: *usize, max_val: u16) TzError!u16 {
    const start = pos.*;
    var acc: u16 = 0;
    while (pos.* < spec.len and spec[pos.*] >= '0' and spec[pos.*] <= '9') {
        acc = acc * 10 + (spec[pos.*] - '0');
        if (acc > max_val) return error.InvalidTz;
        pos.* += 1;
    }
    if (pos.* == start) return error.InvalidTz;
    return acc;
}

fn ruleToUtcEpoch(year: u16, rule: DstRule, pre_offset_min: i16) i64 {
    const dim = daysInMonth(year, rule.month);
    const first_epoch = dateTimeToEpoch(.{
        .year = year,
        .month = rule.month,
        .day = 1,
        .weekday = 0,
        .hour = 0,
        .minute = 0,
        .second = 0,
    });
    const first_wday = epochToDateTime(first_epoch).weekday;
    const delta: u8 = (rule.weekday + 7 - first_wday) % 7;
    var day: u8 = 1 + delta + (rule.week - 1) * 7;
    if (day > dim) day -= 7; // week == 5 ("last") clamps to last occurrence

    const local_epoch = dateTimeToEpoch(.{
        .year = year,
        .month = rule.month,
        .day = day,
        .weekday = rule.weekday,
        .hour = rule.transition_hour,
        .minute = rule.transition_min,
        .second = 0,
    });
    return local_epoch - @as(i64, pre_offset_min) * 60;
}

// ============================================================================
// Unit tests
// ============================================================================

test "PosixTz parses US Eastern, Central European, and IST half-hour rules accurately" {
    const est = try PosixTz.parse("EST5EDT,M3.2.0,M11.1.0");
    try std.testing.expectEqual(@as(i16, -300), est.std_offset_min);
    try std.testing.expectEqual(@as(i16, -240), est.dst_offset_min);
    // 2026-03-08 is 2nd Sunday of March: 06:59Z -> EST (-300), 07:01Z -> EDT (-240)
    const before_dst = dateTimeToEpoch(.{ .year = 2026, .month = 3, .day = 8, .weekday = 0, .hour = 6, .minute = 59, .second = 0 });
    const after_dst = dateTimeToEpoch(.{ .year = 2026, .month = 3, .day = 8, .weekday = 0, .hour = 7, .minute = 1, .second = 0 });
    try std.testing.expectEqual(@as(i16, -300), est.offsetMinutesAtUtc(before_dst));
    try std.testing.expectEqual(@as(i16, -240), est.offsetMinutesAtUtc(after_dst));

    const ist = try PosixTz.parse("IST-5:30");
    try std.testing.expectEqual(@as(i16, 330), ist.std_offset_min);
    try std.testing.expect(!ist.has_dst);

    const cet = try PosixTz.parse("CET-1CEST,M3.5.0,M10.5.0/3");
    try std.testing.expectEqual(@as(i16, 60), cet.std_offset_min);
    try std.testing.expectEqual(@as(i16, 120), cet.dst_offset_min);
}

test "computeNextWakeUtc respects skip-next-wake, vacation mode, and DST transition" {
    const est = try PosixTz.parse("EST5EDT,M3.2.0,M11.1.0");
    var st = state.EspressoNetState.init();
    // 2026-03-09 (Monday) is right after US spring-forward (EDT = UTC-4).
    // 06:30 EDT = 10:30 UTC. Start at Sun 2026-03-08 20:00 UTC.
    const sun_eve = dateTimeToEpoch(.{ .year = 2026, .month = 3, .day = 8, .weekday = 0, .hour = 20, .minute = 0, .second = 0 });
    const wake1 = computeNextWakeUtc(sun_eve, &st.schedule, false, false, est).?;
    const local_wake1 = est.utcToLocal(wake1);
    try std.testing.expectEqual(@as(u8, 1), local_wake1.weekday); // Monday
    try std.testing.expectEqual(@as(u8, 6), local_wake1.hour);
    try std.testing.expectEqual(@as(u8, 30), local_wake1.minute);

    // Skip-next-wake jumps to Tuesday 06:30 EDT.
    const wake_skip = computeNextWakeUtc(sun_eve, &st.schedule, false, true, est).?;
    try std.testing.expectEqual(@as(u8, 2), est.utcToLocal(wake_skip).weekday);

    // Vacation disables wakes completely.
    try std.testing.expect(computeNextWakeUtc(sun_eve, &st.schedule, true, false, est) == null);
}

test "NtpRtcSync validates SNTPv4 response and packs CRC32-verified MRAM record" {
    var st = state.EspressoNetState.init();
    var sync = try NtpRtcSync.init("EST5EDT,M3.2.0,M11.1.0");

    const t1_ms: i64 = 1_772_970_000_000;
    var req_buf: [sntp.packet_len]u8 = undefined;
    const req_len = try sync.buildRequest(&req_buf, t1_ms);
    const req_pkt = try sntp.Packet.parse(req_buf[0..req_len]);

    // Build valid stratum-2 server reply +500 ms ahead of local clock.
    const srv_pkt: sntp.Packet = .{
        .leap = 0,
        .version = sntp.ntp_version,
        .mode = sntp.mode_server,
        .stratum = 2,
        .orig_ts = req_pkt.tx_ts,
        .rx_ts = sntp.NtpTimestamp.fromUnixMs(t1_ms + 510),
        .tx_ts = sntp.NtpTimestamp.fromUnixMs(t1_ms + 520),
    };
    var resp_buf: [sntp.packet_len]u8 = undefined;
    _ = try srv_pkt.encode(&resp_buf);

    const rec = try sync.applyResponse(&resp_buf, t1_ms + 30, &st);
    try std.testing.expect(rec.isValid());
    try std.testing.expectEqual(@as(u32, 1), sync.sync_count);

    // Corrupting a single byte invalidates MRAM CRC32.
    var bad = rec;
    bad.schedule[1].hour ^= 1;
    try std.testing.expect(!bad.isValid());

    // Stratum 0 (Kiss-o'-Death) is rejected cleanly.
    var kod_pkt = srv_pkt;
    kod_pkt.stratum = 0;
    _ = try kod_pkt.encode(&resp_buf);
    try std.testing.expectError(error.InvalidStratum, sync.applyResponse(&resp_buf, t1_ms + 30, &st));
}
