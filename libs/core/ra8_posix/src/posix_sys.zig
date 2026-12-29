//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig POSIX OS syscall and libc helpers for Linux and Darwin.

const builtin = @import("builtin");
const std = @import("std");

pub const StatMeta = struct {
    dev: u64 = 0,
    ino: u64 = 0,
    mode: u32 = 0,
    size: u64 = 0,
    btime_sec: i64 = 0,
    btime_nsec: c_long = 0,
    mtime_sec: i64 = 0,
    mtime_nsec: c_long = 0,
    atime_sec: i64 = 0,
    atime_nsec: c_long = 0,
};

pub const Statvfs = if (builtin.os.tag == .linux) extern struct {
    f_bsize: c_ulong = 0,
    f_frsize: c_ulong = 0,
    f_blocks: u64 = 0,
    f_bfree: u64 = 0,
    f_bavail: u64 = 0,
    f_files: u64 = 0,
    f_ffree: u64 = 0,
    f_favail: u64 = 0,
    f_fsid: c_ulong = 0,
    f_flag: c_ulong = 0,
    f_namemax: c_ulong = 0,
    __f_spare: [6]c_int = @splat(0),
} else if (builtin.os.tag.isDarwin()) extern struct {
    f_bsize: c_ulong = 0,
    f_frsize: c_ulong = 0,
    f_blocks: u32 = 0,
    f_bfree: u32 = 0,
    f_bavail: u32 = 0,
    f_files: u32 = 0,
    f_ffree: u32 = 0,
    f_favail: u32 = 0,
    f_fsid: c_ulong = 0,
    f_flag: c_ulong = 0,
    f_namemax: c_ulong = 0,
} else void;

pub const Tm = extern struct {
    tm_sec: c_int = 0,
    tm_min: c_int = 0,
    tm_hour: c_int = 0,
    tm_mday: c_int = 0,
    tm_mon: c_int = 0,
    tm_year: c_int = 0,
    tm_wday: c_int = 0,
    tm_yday: c_int = 0,
    tm_isdst: c_int = 0,
    tm_gmtoff: c_long = 0,
    tm_zone: ?[*:0]const u8 = null,
};

pub extern "c" fn syscall(number: c_long, ...) c_long;
pub extern "c" fn fstatvfs(fd: c_int, buf: *Statvfs) c_int;
/// Pure-Zig UTC calendar breakdown replacing libc `gmtime_r`.
pub fn gmtime_r(timep: *const std.posix.system.time_t, result: *Tm) ?*Tm {
    const secs_per_400_years: i128 = 146_097 * @as(i128, std.time.epoch.secs_per_day);
    const raw_sec: i128 = timep.*;
    const cycles = @divFloor(raw_sec, secs_per_400_years);
    const rem: u64 = @intCast(@mod(raw_sec, secs_per_400_years));

    const epoch_secs = std.time.epoch.EpochSeconds{ .secs = rem };
    const epoch_day = epoch_secs.getEpochDay();
    const day_secs = epoch_secs.getDaySeconds();
    const year_day = epoch_day.calculateYearDay();
    const month_day = year_day.calculateMonthDay();

    const full_year: i128 = @as(i128, year_day.year) + cycles * 400;
    const tm_year_i128 = full_year - 1900;
    if (tm_year_i128 < std.math.minInt(c_int) or tm_year_i128 > std.math.maxInt(c_int)) {
        return null;
    }

    // 1970-01-01 was Thursday (4); 400 Gregorian years = 146097 days = 20871 * 7.
    const wday: c_int = @intCast((@as(u64, epoch_day.day) + 4) % 7);

    result.* = .{
        .tm_sec = @intCast(day_secs.getSecondsIntoMinute()),
        .tm_min = @intCast(day_secs.getMinutesIntoHour()),
        .tm_hour = @intCast(day_secs.getHoursIntoDay()),
        .tm_mday = @as(c_int, month_day.day_index) + 1,
        .tm_mon = @as(c_int, month_day.month.numeric()) - 1,
        .tm_year = @intCast(tm_year_i128),
        .tm_wday = wday,
        .tm_yday = @intCast(year_day.day),
        .tm_isdst = 0,
        .tm_gmtoff = 0,
        .tm_zone = null,
    };
    return result;
}
pub extern "c" fn __getdirentries64(fd: c_int, buf_ptr: [*]u8, buf_len: usize, basep: *i64) isize;

pub const rename_noreplace_flag: c_uint = 1 << 0;

pub fn statFd(fd: c_int, out: *StatMeta) c_int {
    if (comptime builtin.os.tag == .linux) {
        var stx: std.os.linux.Statx = std.mem.zeroes(std.os.linux.Statx);
        const mask: std.os.linux.STATX = .{ .TYPE = true, .MODE = true, .INO = true, .SIZE = true, .ATIME = true, .MTIME = true };
        if (std.posix.system.statx(fd, "", std.os.linux.AT.EMPTY_PATH, mask, &stx) != 0) {
            return std.posix.system._errno().*;
        }
        out.* = fromStatx(&stx);
        return 0;
    } else if (comptime builtin.os.tag.isDarwin()) {
        var st: std.posix.system.Stat = std.mem.zeroes(std.posix.system.Stat);
        if (std.posix.system.fstat(fd, &st) != 0) return std.posix.system._errno().*;
        out.* = fromDarwinStat(&st);
        return 0;
    } else {
        return @backingInt(std.posix.E.NOTSUP);
    }
}

pub fn statAtNoFollow(parent_fd: c_int, path: [*:0]const u8, out: *StatMeta) c_int {
    if (comptime builtin.os.tag == .linux) {
        var stx: std.os.linux.Statx = std.mem.zeroes(std.os.linux.Statx);
        const mask: std.os.linux.STATX = .{ .TYPE = true, .MODE = true, .INO = true, .SIZE = true, .ATIME = true, .MTIME = true };
        if (std.posix.system.statx(parent_fd, path, std.posix.AT.SYMLINK_NOFOLLOW, mask, &stx) != 0) {
            return std.posix.system._errno().*;
        }
        out.* = fromStatx(&stx);
        return 0;
    } else if (comptime builtin.os.tag.isDarwin()) {
        var st: std.posix.system.Stat = std.mem.zeroes(std.posix.system.Stat);
        if (std.posix.system.fstatat(parent_fd, path, &st, std.posix.AT.SYMLINK_NOFOLLOW) != 0) {
            return std.posix.system._errno().*;
        }
        out.* = fromDarwinStat(&st);
        return 0;
    } else {
        return @backingInt(std.posix.E.NOTSUP);
    }
}

pub fn statRootPath(out: *StatMeta) c_int {
    if (comptime builtin.os.tag == .linux) {
        var stx: std.os.linux.Statx = std.mem.zeroes(std.os.linux.Statx);
        const mask: std.os.linux.STATX = .{ .TYPE = true, .MODE = true, .INO = true, .SIZE = true };
        if (std.posix.system.statx(std.posix.AT.FDCWD, "/", 0, mask, &stx) != 0) {
            return std.posix.system._errno().*;
        }
        out.* = fromStatx(&stx);
        return 0;
    } else if (comptime builtin.os.tag.isDarwin()) {
        var st: std.posix.system.Stat = std.mem.zeroes(std.posix.system.Stat);
        if (std.posix.system.stat("/", &st) != 0) return std.posix.system._errno().*;
        out.* = fromDarwinStat(&st);
        return 0;
    } else {
        return @backingInt(std.posix.E.NOTSUP);
    }
}

fn fromStatx(stx: *const std.os.linux.Statx) StatMeta {
    const dev: u64 = (@as(u64, stx.dev_major) << 32) | @as(u64, stx.dev_minor);
    return .{
        .dev = dev,
        .ino = stx.ino,
        .mode = stx.mode,
        .size = stx.size,
        .mtime_sec = stx.mtime.sec,
        .mtime_nsec = @intCast(stx.mtime.nsec),
        .atime_sec = stx.atime.sec,
        .atime_nsec = @intCast(stx.atime.nsec),
    };
}

fn fromDarwinStat(st: *const std.posix.system.Stat) StatMeta {
    return .{
        .dev = @bitCast(@as(i64, st.dev)),
        .ino = st.ino,
        .mode = st.mode,
        .size = @intCast(st.size),
        .btime_sec = st.birthtimespec.sec,
        .btime_nsec = st.birthtimespec.nsec,
        .mtime_sec = st.mtimespec.sec,
        .mtime_nsec = st.mtimespec.nsec,
        .atime_sec = st.atimespec.sec,
        .atime_nsec = st.atimespec.nsec,
    };
}
