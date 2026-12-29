//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The wall-clock seam and the packing of a reading into on-disk fields: the
//! clamp policy, the FAT and exFAT packers, the installed-clock state behind
//! them, and the entry stampers the create/write/rename paths call. Ported
//! whole from sibling modules (RA8FW-1120);

const std = @import("std");
const c = @import("standalone_fs_types.zig");
const fs_fat_core = @import("ra8_fs_fat_core.zig");
const fs_prim = @import("ra8_fs_fat_prim.zig");

const ok: u16 = c.ra8_ok;
const err_invalid: u16 = c.ra8_err_invalid_arg;

// On-disk layout constants (ra8_fs_fat_time_internal).
const epoch_year: u32 = @intCast(c.fs_time_epoch_year);
const year_max: u32 = @intCast(c.fs_time_year_max);
const month_min: u32 = @intCast(c.fs_time_month_min);
const month_max: u32 = @intCast(c.fs_time_month_max);
const day_min: u32 = @intCast(c.fs_time_day_min);
const day_max: u32 = @intCast(c.fs_time_day_max);
const hour_max: u32 = @intCast(c.fs_time_hour_max);
const minute_max: u32 = @intCast(c.fs_time_minute_max);
const second_max: u32 = @intCast(c.fs_time_second_max);
const centi_max: u32 = @intCast(c.fs_time_centi_max);
const second_div: u32 = @intCast(c.fs_time_second_div);
const centi_per_second: u32 = @intCast(c.fs_centi_per_second);

const utc_span_min: i16 = @intCast(c.fs_utc_span_min);
const utc_span_max: i16 = @intCast(c.fs_utc_span_max);
const utc_step_min: i32 = @intCast(c.fs_utc_step_min);
const utc_unknown: u8 = @intCast(c.fs_utc_unknown);
const utc_valid_bit: u32 = @intCast(c.fs_utc_valid_bit);
const utc_field_mask: u32 = @intCast(c.fs_utc_field_mask);

const date_shift_year: u5 = @intCast(c.fs_date_shift_year);
const date_shift_month: u5 = @intCast(c.fs_date_shift_month);
const time_shift_hour: u5 = @intCast(c.fs_time_shift_hour);
const time_shift_minute: u5 = @intCast(c.fs_time_shift_minute);
const xf_shift_date: u5 = @intCast(c.fs_xf_shift_date);
const xf_shift_month: u5 = @intCast(c.fs_xf_shift_month);
const xf_shift_year: u5 = @intCast(c.fs_xf_shift_year);

const off_crt_time_tenth: usize = @intCast(c.dir_off_crt_time_tenth);
const off_crt_time: usize = @intCast(c.dir_off_crt_time);
const off_crt_date: usize = @intCast(c.dir_off_crt_date);
const off_lst_acc_date: usize = @intCast(c.dir_off_lst_acc_date);
const off_wrt_time: usize = @intCast(c.dir_off_wrt_time);
const off_wrt_date: usize = @intCast(c.dir_off_wrt_date);
const off_file_ctime: usize = @intCast(c.exfat_off_file_ctime);
const off_file_mtime: usize = @intCast(c.exfat_off_file_mtime);
const off_file_atime: usize = @intCast(c.exfat_off_file_atime);
const off_file_c10ms: usize = @intCast(c.exfat_off_file_c10ms);
const off_file_m10ms: usize = @intCast(c.exfat_off_file_m10ms);
const off_file_cutc: usize = @intCast(c.exfat_off_file_cutc);
const off_file_mutc: usize = @intCast(c.exfat_off_file_mutc);
const off_file_autc: usize = @intCast(c.exfat_off_file_autc);

/// One reading already packed into the two 16-bit FAT words plus tenths.
/// Every entry stamping call produces one, so a file's create, write and
/// access fields describe the same instant.
pub const FatStamp = struct {
    date: u16,
    time: u16,
    tenth: u8,
};

/// One reading packed into exFAT's 32-bit stamp plus the 10 ms increment and
/// the UtcOffset byte the FAT layout has no room for.
pub const ExfatStamp = struct {
    stamp: u32,
    inc10: u8,
    utc: u8,
};

// The installed calendar binding, copied from the caller's struct so a
// binding built as a compound literal or on the installing function's stack
// stays valid. `clock_bound` is kept separate so "no clock" is one
// predictable branch rather than a null test on a function pointer.
var active_clock: c.FsClock = .{};
var clock_bound: bool = false;

/// Clamp `v` into the closed range [lo, hi]. The whole clamping policy in one
/// place: a clock that returns nonsense degrades the stamp, it does not fail
/// the write.
fn clamp_u32(v: u32, lo: u32, hi: u32) u32 {
    if (v < lo) {
        return lo;
    }
    if (v > hi) {
        return hi;
    }
    return v;
}

/// Clamp every field of a broken-down time into its on-disk range, in place:
/// year into [1980, 2107], month/day/hour/minute/second/centisecond into
/// their legal spans. `utc_offset_min` is left untouched; `utc_byte`
/// validates it at pack time.
pub fn clamp_datetime(t: *c.FsDateTime) void {
    t.year = @intCast(clamp_u32(t.year, epoch_year, year_max));
    t.month = @intCast(clamp_u32(t.month, month_min, month_max));
    t.day = @intCast(clamp_u32(t.day, day_min, day_max));
    t.hour = @intCast(clamp_u32(t.hour, 0, hour_max));
    t.minute = @intCast(clamp_u32(t.minute, 0, minute_max));
    t.second = @intCast(clamp_u32(t.second, 0, second_max));
    t.centisecond = @intCast(clamp_u32(t.centisecond, 0, centi_max));
}

/// Read the installed clock, or hand back the FAT epoch. The out struct is
/// epoch-initialised first, so every path (no binding, a `now()` that fails,
/// a `now()` that succeeds) leaves a fully populated, clamped reading.
/// Returns whether the fields came from a real clock; the caller must not
/// attach a UTC offset to an epoch placeholder.
pub fn now_or_epoch(out: *c.FsDateTime) bool {
    out.* = .{};
    out.year = @intCast(epoch_year);
    out.month = @intCast(month_min);
    out.day = @intCast(day_min);
    var real = false;
    if (clock_bound) {
        if (active_clock.now) |now_fn| {
            var got: c.FsDateTime = .{};
            if (now_fn(active_clock.ctx, &got) == c.ra8_ok) {
                out.* = got;
                real = true;
            }
        }
    }
    clamp_datetime(out);
    return real;
}

/// Count the 10 ms increments the 2-second stamp granularity discards: the
/// odd second contributes a whole 100 and the hundredths contribute the rest.
pub fn tenths_of(t: *const c.FsDateTime) u8 {
    const odd: u32 = @as(u32, t.second) % second_div;
    const centi: u32 = clamp_u32(@as(u32, t.centisecond), 0, centi_max);
    return @intCast((odd * centi_per_second) + centi);
}

/// Encode a UTC offset in minutes as an exFAT `UtcOffset` byte: bit 7 is
/// OffsetValid, bits 6:0 the offset in 15-minute two's-complement steps. An
/// offset that is not a whole 15-minute step, or that falls outside
/// UTC-12:00..UTC+14:00, cannot be expressed, so it is recorded as "not
/// valid" rather than rounded into a lie about which zone the civil time
/// belongs to.
pub fn utc_byte(minutes: i16) u8 {
    if (minutes < utc_span_min) {
        return utc_unknown;
    }
    if (minutes > utc_span_max) {
        return utc_unknown;
    }
    if (@rem(@as(i32, minutes), utc_step_min) != 0) {
        return utc_unknown;
    }
    const steps: i32 = @divTrunc(@as(i32, minutes), utc_step_min);
    return @intCast(utc_valid_bit | (@as(u32, @bitCast(steps)) & utc_field_mask));
}

/// Pack an already-clamped reading into FAT's two words plus the tenths
/// (MS FAT spec sec 6): date `(year - 1980) << 9 | month << 5 | day`, time
/// `hour << 11 | minute << 5 | second / 2`. Takes the reading as an argument
/// rather than reading the clock, so the clock-driven stamps and the
/// caller-chosen `utime` timestamps share one packing.
pub fn fat_pack(t: *const c.FsDateTime, out: *FatStamp) void {
    var clamped = t.*;
    clamp_datetime(&clamped);
    const years: u32 = @as(u32, clamped.year) - epoch_year;
    out.date = @intCast((years << date_shift_year) |
        (@as(u32, clamped.month) << date_shift_month) | @as(u32, clamped.day));
    out.time = @intCast((@as(u32, clamped.hour) << time_shift_hour) |
        (@as(u32, clamped.minute) << time_shift_minute) |
        (@as(u32, clamped.second) / second_div));
    out.tenth = tenths_of(&clamped);
}

/// Pack the installed clock's reading into FAT's two words plus tenths. FAT
/// has no offset field, so a real reading and the epoch placeholder pack
/// identically.
pub fn fat_stamp_now(out: *FatStamp) void {
    var t: c.FsDateTime = .{};
    _ = now_or_epoch(&t);
    fat_pack(&t, out);
}

/// Pack an already-clamped reading into exFAT's stamp plus side fields
/// (exFAT spec sec 7.4.8): the low 16 bits are FAT's time word and the high
/// 16 bits FAT's date word, which is why the shifts are shared with
/// `fat_pack`. `real` selects whether the UtcOffset is honoured or recorded
/// as unknown: the epoch placeholder is not a real instant, so saying "this
/// is UTC" about it would be a fabrication.
pub fn exfat_pack(t: *const c.FsDateTime, real: bool, out: *ExfatStamp) void {
    var clamped = t.*;
    clamp_datetime(&clamped);
    const years: u32 = @as(u32, clamped.year) - epoch_year;
    const date: u32 = (years << xf_shift_year) |
        (@as(u32, clamped.month) << xf_shift_month) | @as(u32, clamped.day);
    const time: u32 = (@as(u32, clamped.hour) << time_shift_hour) |
        (@as(u32, clamped.minute) << time_shift_minute) |
        (@as(u32, clamped.second) / second_div);
    out.stamp = @intCast((date << xf_shift_date) | time);
    out.inc10 = tenths_of(&clamped);
    out.utc = if (real) utc_byte(clamped.utc_offset_min) else utc_unknown;
}

/// Pack the installed clock's reading into exFAT's stamp plus side fields,
/// forwarding whether the reading is real so the epoch placeholder never
/// carries a fabricated UtcOffset.
pub fn exfat_stamp_now(out: *ExfatStamp) void {
    var t: c.FsDateTime = .{};
    const real = now_or_epoch(&t);
    exfat_pack(&t, real, out);
}

/// Stamp a fresh FAT directory entry's create, write, and access fields.
pub fn fat_entry_stamp_create(entry: [*]u8) void {
    var s = FatStamp{ .date = 0, .time = 0, .tenth = 0 };
    fat_stamp_now(&s);
    entry[off_crt_time_tenth] = s.tenth;
    fs_prim.wr16(entry + off_crt_time, s.time);
    fs_prim.wr16(entry + off_crt_date, s.date);
    fs_prim.wr16(entry + off_lst_acc_date, s.date);
    fs_prim.wr16(entry + off_wrt_time, s.time);
    fs_prim.wr16(entry + off_wrt_date, s.date);
}

/// Stamp a FAT entry's write and access fields.
pub fn fat_entry_stamp_write(entry: [*]u8) void {
    var s = FatStamp{ .date = 0, .time = 0, .tenth = 0 };
    fat_stamp_now(&s);
    fs_prim.wr16(entry + off_wrt_time, s.time);
    fs_prim.wr16(entry + off_wrt_date, s.date);
    fs_prim.wr16(entry + off_lst_acc_date, s.date);
}

/// Stamp a FAT entry's access field.
pub fn fat_entry_stamp_access(entry: [*]u8) void {
    var s = FatStamp{ .date = 0, .time = 0, .tenth = 0 };
    fat_stamp_now(&s);
    fs_prim.wr16(entry + off_lst_acc_date, s.date);
}

/// Stamp a fresh exFAT file entry's create, write, and access stamps.
pub fn exfat_file_stamp_create(file_entry: [*]u8) void {
    var s = ExfatStamp{ .stamp = 0, .inc10 = 0, .utc = 0 };
    exfat_stamp_now(&s);
    fs_fat_core.wr32(file_entry + off_file_ctime, s.stamp);
    fs_fat_core.wr32(file_entry + off_file_mtime, s.stamp);
    fs_fat_core.wr32(file_entry + off_file_atime, s.stamp);
    file_entry[off_file_c10ms] = s.inc10;
    file_entry[off_file_m10ms] = s.inc10;
    file_entry[off_file_cutc] = s.utc;
    file_entry[off_file_mutc] = s.utc;
    file_entry[off_file_autc] = s.utc;
}

/// Stamp an exFAT file entry's write and access stamps.
pub fn exfat_file_stamp_write(file_entry: [*]u8) void {
    var s = ExfatStamp{ .stamp = 0, .inc10 = 0, .utc = 0 };
    exfat_stamp_now(&s);
    fs_fat_core.wr32(file_entry + off_file_mtime, s.stamp);
    fs_fat_core.wr32(file_entry + off_file_atime, s.stamp);
    file_entry[off_file_m10ms] = s.inc10;
    file_entry[off_file_mutc] = s.utc;
    file_entry[off_file_autc] = s.utc;
}

/// Stamp an exFAT file entry's access stamp.
pub fn exfat_file_stamp_access(file_entry: [*]u8) void {
    var s = ExfatStamp{ .stamp = 0, .inc10 = 0, .utc = 0 };
    exfat_stamp_now(&s);
    fs_fat_core.wr32(file_entry + off_file_atime, s.stamp);
    file_entry[off_file_autc] = s.utc;
}

/// Stamp a FAT entry's individual times from caller-chosen readings; a null
/// reading leaves that field untouched. Each reading is clamped first.
pub fn fat_entry_set_times(
    entry: [*]u8,
    create: ?*const c.FsDateTime,
    modify: ?*const c.FsDateTime,
    access: ?*const c.FsDateTime,
) void {
    if (create) |cr| {
        var t: c.FsDateTime = cr.*;
        clamp_datetime(&t);
        var s = FatStamp{ .date = 0, .time = 0, .tenth = 0 };
        fat_pack(&t, &s);
        entry[off_crt_time_tenth] = s.tenth;
        fs_prim.wr16(entry + off_crt_time, s.time);
        fs_prim.wr16(entry + off_crt_date, s.date);
    }
    if (modify) |mo| {
        var t: c.FsDateTime = mo.*;
        clamp_datetime(&t);
        var s = FatStamp{ .date = 0, .time = 0, .tenth = 0 };
        fat_pack(&t, &s);
        fs_prim.wr16(entry + off_wrt_time, s.time);
        fs_prim.wr16(entry + off_wrt_date, s.date);
    }
    if (access) |ac| {
        var t: c.FsDateTime = ac.*;
        clamp_datetime(&t);
        var s = FatStamp{ .date = 0, .time = 0, .tenth = 0 };
        fat_pack(&t, &s);
        fs_prim.wr16(entry + off_lst_acc_date, s.date);
    }
}

/// Stamp an exFAT file entry's individual times from caller-chosen readings;
/// a null reading leaves that stamp untouched. Each reading is clamped first,
/// and every reading is a real instant, so its UtcOffset is honoured.
pub fn exfat_file_set_times(
    file_entry: [*]u8,
    create: ?*const c.FsDateTime,
    modify: ?*const c.FsDateTime,
    access: ?*const c.FsDateTime,
) void {
    if (create) |cr| {
        var t: c.FsDateTime = cr.*;
        clamp_datetime(&t);
        var s = ExfatStamp{ .stamp = 0, .inc10 = 0, .utc = 0 };
        exfat_pack(&t, true, &s);
        fs_fat_core.wr32(file_entry + off_file_ctime, s.stamp);
        file_entry[off_file_c10ms] = s.inc10;
        file_entry[off_file_cutc] = s.utc;
    }
    if (modify) |mo| {
        var t: c.FsDateTime = mo.*;
        clamp_datetime(&t);
        var s = ExfatStamp{ .stamp = 0, .inc10 = 0, .utc = 0 };
        exfat_pack(&t, true, &s);
        fs_fat_core.wr32(file_entry + off_file_mtime, s.stamp);
        file_entry[off_file_m10ms] = s.inc10;
        file_entry[off_file_mutc] = s.utc;
    }
    if (access) |ac| {
        var t: c.FsDateTime = ac.*;
        clamp_datetime(&t);
        var s = ExfatStamp{ .stamp = 0, .inc10 = 0, .utc = 0 };
        exfat_pack(&t, true, &s);
        fs_fat_core.wr32(file_entry + off_file_atime, s.stamp);
        file_entry[off_file_autc] = s.utc;
    }
}

/// Install (or remove) the calendar source used to stamp files. The binding
/// is copied; a null pointer goes back to the epoch default, and a non-null
/// binding whose `now` is null is rejected without touching the installed one.
pub fn ra8_fs_set_clock(clock: ?*const c.FsClock) u16 {
    const clk = clock orelse {
        clock_bound = false;
        active_clock = .{};
        return ok;
    };
    if (clk.now == null) {
        return err_invalid;
    }
    active_clock = clk.*;
    clock_bound = true;
    return ok;
}

test {
    _ = unit_tests;
}

const unit_tests = struct {
    //
    // The wall-clock seam and the stamp packers (RA8FW-1120): the clamp policy,
    // the FAT and exFAT packings, the UtcOffset byte, and the installed-clock
    // state behind the entry stampers.

    const fs = @import("root.zig");
    const time = fs.time;
    const fake = @import("fs_walker_fake.zig");

    const expect = std.testing.expect;

    const expectEqual = std.testing.expectEqual;

    // A civil reading in FsDateTime shape.
    fn dt(year: u16, month: u8, day: u8, hour: u8, minute: u8, second: u8, centi: u8, utc: i16) c.FsDateTime {
        return .{
            .year = year,
            .utc_offset_min = utc,
            .month = month,
            .day = day,
            .hour = hour,
            .minute = minute,
            .second = second,
            .centisecond = centi,
        };
    }

    // 2026-11-04 packed the FAT way, for assertions.
    const ref_date: u16 = (46 << 9) | (11 << 5) | 4; // 0x5D64
    const ref_time: u16 = (15 << 11) | (0 << 5) | 0; // 15:00:00.5 odd second -> seconds/2 = 0

    test "clamp_datetime snaps every field into the on-disk range" {
        _ = fake.reset(@fromBackingInt(@intCast(0)));
        var t = dt(1979, 13, 0, 24, 60, 60, 100, 300);
        time.clamp_datetime(&t);
        try expectEqual(@as(u16, 1980), t.year);
        try expectEqual(@as(u8, 12), t.month);
        try expectEqual(@as(u8, 1), t.day);
        try expectEqual(@as(u8, 23), t.hour);
        try expectEqual(@as(u8, 59), t.minute);
        try expectEqual(@as(u8, 59), t.second);
        try expectEqual(@as(u8, 99), t.centisecond);
        try expectEqual(@as(i16, 300), t.utc_offset_min); // untouched here; utc_byte rules it
        var late = dt(3000, 7, 4, 12, 0, 0, 0, 0);
        time.clamp_datetime(&late);
        try expectEqual(@as(u16, 2107), late.year);
    }

    test "fat_pack packs the MS FAT spec sec 6 fields" {
        const t = dt(2026, 11, 4, 15, 0, 1, 50, 90);
        var s = time.FatStamp{ .date = 0, .time = 0, .tenth = 0 };
        time.fat_pack(&t, &s);
        try expectEqual(ref_date, s.date);
        try expectEqual(ref_time, s.time);
        try expectEqual(@as(u8, 150), s.tenth); // odd second -> 100, plus 50 hundredths
        var epoch = time.FatStamp{ .date = 0, .time = 0, .tenth = 0 };
        const e = dt(1980, 1, 1, 0, 0, 0, 0, 0);
        time.fat_pack(&e, &epoch);
        try expectEqual(@as(u16, @intCast(c.fs_time_epoch_fat_date)), epoch.date);
        try expectEqual(@as(u16, 0), epoch.time);
        try expectEqual(@as(u8, 0), epoch.tenth);
    }

    test "utc_byte encodes whole 15-minute steps and refuses the rest" {
        try expectEqual(@as(u8, 0x86), time.utc_byte(90)); // +6 steps, OffsetValid
        try expectEqual(@as(u8, 0xB8), time.utc_byte(840)); // UTC+14:00, the span's top
        try expectEqual(@as(u8, 0xD0), time.utc_byte(-720)); // -48 steps, 7-bit two's complement
        try expectEqual(@as(u8, c.fs_utc_unknown), time.utc_byte(-750)); // below the span
        try expectEqual(@as(u8, c.fs_utc_unknown), time.utc_byte(33)); // not a 15-minute step
    }

    test "exfat_pack shares the date half and honours the offset only when real" {
        const t = dt(2026, 11, 4, 15, 0, 1, 50, 90);
        var real = time.ExfatStamp{ .stamp = 0, .inc10 = 0, .utc = 0 };
        time.exfat_pack(&t, true, &real);
        try expectEqual(@as(u32, (@as(u32, ref_date) << 16) | ref_time), real.stamp);
        try expectEqual(@as(u8, 150), real.inc10);
        try expectEqual(@as(u8, 0x86), real.utc);
        var epoch = time.ExfatStamp{ .stamp = 0, .inc10 = 0, .utc = 0 };
        const e = dt(1980, 1, 1, 0, 0, 0, 0, 90);
        time.exfat_pack(&e, false, &epoch); // placeholder: no fabricated UtcOffset
        try expectEqual(@as(u32, @as(u32, @intCast(c.fs_time_epoch_fat_date)) << 16), epoch.stamp);
        try expectEqual(@as(u8, 0), epoch.inc10);
        try expectEqual(@as(u8, c.fs_utc_unknown), epoch.utc);
    }

    fn fixed_now(ctx: ?*anyopaque, out: *c.FsDateTime) u16 {
        _ = ctx;
        out.* = dt(2026, 11, 4, 15, 30, 0, 0, 330);
        return c.ra8_ok;
    }

    fn failing_now(ctx: ?*anyopaque, out: *c.FsDateTime) u16 {
        _ = ctx;
        _ = out;
        return c.ra8_err_not_found;
    }

    test "the installed clock stamps; its failure and removal fall back to the epoch" {
        defer _ = time.ra8_fs_set_clock(null);
        // No binding: the epoch placeholder, never zero fields.
        _ = time.ra8_fs_set_clock(null);
        var s = time.FatStamp{ .date = 0, .time = 0, .tenth = 0 };
        time.fat_stamp_now(&s);
        try expectEqual(@as(u16, @intCast(c.fs_time_epoch_fat_date)), s.date);
        // A `now` of null is rejected, and the installed binding is unchanged.
        const bad = c.FsClock{ .now = null, .ctx = null };
        try expectEqual(@as(u16, @intCast(c.ra8_err_invalid_arg)), time.ra8_fs_set_clock(&bad));
        // Install a working clock: every stamp comes from it, clamped or not.
        const good = c.FsClock{ .now = fixed_now, .ctx = null };
        try expectEqual(@as(u16, @intCast(c.ra8_ok)), time.ra8_fs_set_clock(&good));
        time.fat_stamp_now(&s);
        try expectEqual(@as(u16, ref_date), s.date);
        try expectEqual(@as(u16, (15 << 11) | (30 << 5) | 0), s.time);
        // A `now()` that fails falls back to the epoch for that one stamp.
        const broken = c.FsClock{ .now = failing_now, .ctx = null };
        try expectEqual(@as(u16, @intCast(c.ra8_ok)), time.ra8_fs_set_clock(&broken));
        time.fat_stamp_now(&s);
        try expectEqual(@as(u16, @intCast(c.fs_time_epoch_fat_date)), s.date);
        // Uninstall: back to the epoch default.
        try expectEqual(@as(u16, @intCast(c.ra8_ok)), time.ra8_fs_set_clock(null));
        time.fat_stamp_now(&s);
        try expectEqual(@as(u16, @intCast(c.fs_time_epoch_fat_date)), s.date);
    }

    test "the entry stampers write the packed fields at the spec offsets" {
        defer _ = time.ra8_fs_set_clock(null);
        _ = time.ra8_fs_set_clock(null);
        var entry: [32]u8 = undefined;
        @memset(&entry, 0);
        time.fat_entry_stamp_create(&entry);
        try expectEqual(@as(u8, 0), entry[13]);
        try expectEqual(@as(u16, 0), std.mem.readInt(u16, entry[14..16], .little));
        try expectEqual(@as(u16, @intCast(c.fs_time_epoch_fat_date)), std.mem.readInt(u16, entry[16..18], .little));
        try expectEqual(@as(u16, @intCast(c.fs_time_epoch_fat_date)), std.mem.readInt(u16, entry[18..20], .little));
        try expectEqual(@as(u16, 0), std.mem.readInt(u16, entry[22..24], .little));
        try expectEqual(@as(u16, @intCast(c.fs_time_epoch_fat_date)), std.mem.readInt(u16, entry[24..26], .little));
        var fe: [32]u8 = undefined;
        @memset(&fe, 0);
        time.exfat_file_stamp_access(&fe);
        try expectEqual(@as(u32, @as(u32, @intCast(c.fs_time_epoch_fat_date)) << 16), std.mem.readInt(u32, fe[16..20], .little));
        try expectEqual(@as(u8, c.fs_utc_unknown), fe[24]);
        // Caller-chosen times: modify only, clamped, UtcOffset honoured on exFAT.
        const tmod = dt(2026, 11, 4, 15, 0, 1, 50, 90);
        var e2: [32]u8 = undefined;
        @memset(&e2, 0);
        time.fat_entry_set_times(&e2, null, &tmod, null);
        try expectEqual(ref_time, std.mem.readInt(u16, e2[22..24], .little));
        try expectEqual(ref_date, std.mem.readInt(u16, e2[24..26], .little));
        try expectEqual(@as(u8, 0), e2[13]); // create untouched
        var fe2: [32]u8 = undefined;
        @memset(&fe2, 0);
        time.exfat_file_set_times(&fe2, null, &tmod, null);
        try expectEqual(@as(u32, (@as(u32, ref_date) << 16) | ref_time), std.mem.readInt(u32, fe2[12..16], .little));
        try expectEqual(@as(u8, 150), fe2[21]);
        try expectEqual(@as(u8, 0x86), fe2[23]);
        try expectEqual(@as(u32, 0), std.mem.readInt(u32, fe2[8..12], .little)); // create untouched
    }

    comptime {
        _ = @import("fs_walker_fake.zig");
    }
};
