//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig POSIX OS syscall helpers for Linux and Darwin.

const builtin = @import("builtin");
const std = @import("std");

pub const StatMeta = struct {
    dev: u64 = 0,
    ino: u64 = 0,
    mode: u32 = 0,
    size: u64 = 0,
    btime_sec: i64 = 0,
    btime_nsec: i64 = 0,
    mtime_sec: i64 = 0,
    mtime_nsec: i64 = 0,
    atime_sec: i64 = 0,
    atime_nsec: i64 = 0,
};

pub const SpaceMeta = struct {
    total_bytes: u64 = 0,
    free_bytes: u64 = 0,
    used_bytes: u64 = 0,
};

pub const Tm = struct {
    tm_sec: i32 = 0,
    tm_min: i32 = 0,
    tm_hour: i32 = 0,
    tm_mday: i32 = 0,
    tm_mon: i32 = 0,
    tm_year: i32 = 0,
    tm_wday: i32 = 0,
    tm_yday: i32 = 0,
    tm_isdst: i32 = 0,
    tm_gmtoff: i64 = 0,
    tm_zone: ?[]const u8 = null,
};

pub const rename_noreplace_flag: u32 = 1 << 0;

pub fn toZ(buf: *[512]u8, s: []const u8) ?[:0]const u8 {
    if (s.len >= buf.len) return null;
    if (std.mem.indexOfScalar(u8, s, 0) != null) return null;
    @memcpy(buf[0..s.len], s);
    buf[s.len] = 0;
    return buf[0..s.len :0];
}

/// Zig UTC calendar breakdown replacing libc `gmtime_r`.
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
    if (tm_year_i128 < std.math.minInt(i32) or tm_year_i128 > std.math.maxInt(i32)) {
        return null;
    }

    const wday: i32 = @intCast((@as(u64, epoch_day.day) + 4) % 7);

    result.* = .{
        .tm_sec = @intCast(day_secs.getSecondsIntoMinute()),
        .tm_min = @intCast(day_secs.getMinutesIntoHour()),
        .tm_hour = @intCast(day_secs.getHoursIntoDay()),
        .tm_mday = @as(i32, month_day.day_index) + 1,
        .tm_mon = @as(i32, month_day.month.numeric()) - 1,
        .tm_year = @intCast(tm_year_i128),
        .tm_wday = wday,
        .tm_yday = @intCast(year_day.day),
        .tm_isdst = 0,
        .tm_gmtoff = 0,
        .tm_zone = null,
    };
    return result;
}

pub extern "c" fn __getdirentries64(fd: i32, buf_ptr: [*]u8, buf_len: usize, basep: *i64) isize;

pub fn renameAtNoreplace(old_fd: i32, old_leaf: []const u8, new_fd: i32, new_leaf: []const u8) i32 {
    var old_buf: [512]u8 = undefined;
    var new_buf: [512]u8 = undefined;
    const old_z = toZ(&old_buf, old_leaf) orelse return @backingInt(std.posix.E.INVAL);
    const new_z = toZ(&new_buf, new_leaf) orelse return @backingInt(std.posix.E.INVAL);
    if (comptime builtin.os.tag == .linux) {
        const res = std.os.linux.renameat2(old_fd, old_z.ptr, new_fd, new_z.ptr, .{ .NOREPLACE = true });
        const e = std.os.linux.errno(res);
        return if (e == .SUCCESS) 0 else @intCast(@backingInt(e));
    } else if (comptime builtin.os.tag.isDarwin()) {
        if (std.posix.system.renameatx_np(old_fd, old_z.ptr, new_fd, new_z.ptr, .{ .EXCL = true }) == 0) {
            return 0;
        }
        return std.posix.system._errno().*;
    } else {
        return @backingInt(std.posix.E.NOTSUP);
    }
}

pub fn getdentsRaw(fd: i32, buffer: [*]u8, capacity: u32, out_errno: *i32) i64 {
    out_errno.* = 0;
    if (comptime builtin.os.tag == .linux) {
        const res = std.os.linux.getdents64(fd, buffer, @as(usize, capacity));
        const e = std.os.linux.errno(res);
        if (e != .SUCCESS) {
            out_errno.* = @intCast(@backingInt(e));
            return -1;
        }
        return @intCast(res);
    } else if (comptime builtin.os.tag.isDarwin()) {
        var position: i64 = 0;
        const res = __getdirentries64(fd, buffer, @as(usize, capacity), &position);
        if (res < 0) out_errno.* = std.posix.system._errno().*;
        return @as(i64, res);
    } else {
        out_errno.* = @backingInt(std.posix.E.NOTSUP);
        return -1;
    }
}

pub fn statvfsFd(fd: i32, out: *SpaceMeta) i32 {
    if (comptime builtin.os.tag == .linux) {
        // Linux x86_64/aarch64 struct statfs64 via fstatfs syscall:
        // f_type (0), f_bsize (8), f_blocks (16), f_bfree (24), f_bavail (32), ..., f_frsize (80 on x86_64/aarch64)
        var raw: [128]u8 align(8) = @splat(0);
        const res = std.os.linux.syscall2(.fstatfs, @as(usize, @bitCast(@as(isize, fd))), @intFromPtr(&raw));
        const e = std.os.linux.errno(res);
        if (e != .SUCCESS) return @intCast(@backingInt(e));
        const bsize = std.mem.readInt(u64, raw[8..16], .little);
        const blocks = std.mem.readInt(u64, raw[16..24], .little);
        const bfree = std.mem.readInt(u64, raw[24..32], .little);
        const bavail = std.mem.readInt(u64, raw[32..40], .little);
        const frsize_raw = std.mem.readInt(u64, raw[80..88], .little);
        const unit = if (frsize_raw != 0) frsize_raw else bsize;
        out.total_bytes = blocks *| unit;
        out.free_bytes = bavail *| unit;
        out.used_bytes = out.total_bytes -| (bfree *| unit);
        return 0;
    } else if (comptime builtin.os.tag.isDarwin()) {
        // Darwin struct statfs (fstatfs): f_bsize (u32 @ 0), f_blocks (u64 @ 16), f_bfree (u64 @ 24), f_bavail (u64 @ 32)
        var st: std.posix.system.Statfs = std.mem.zeroes(std.posix.system.Statfs);
        if (std.posix.system.fstatfs(fd, &st) != 0) return std.posix.system._errno().*;
        const unit: u64 = st.f_bsize;
        out.total_bytes = @as(u64, st.f_blocks) *| unit;
        out.free_bytes = @as(u64, st.f_bavail) *| unit;
        out.used_bytes = out.total_bytes -| (@as(u64, st.f_bfree) *| unit);
        return 0;
    } else {
        return @backingInt(std.posix.E.NOTSUP);
    }
}

pub fn statFd(fd: i32, out: *StatMeta) i32 {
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

pub fn statAtNoFollow(parent_fd: i32, path: []const u8, out: *StatMeta) i32 {
    var buf: [512]u8 = undefined;
    const z = toZ(&buf, path) orelse return @backingInt(std.posix.E.INVAL);
    if (comptime builtin.os.tag == .linux) {
        var stx: std.os.linux.Statx = std.mem.zeroes(std.os.linux.Statx);
        const mask: std.os.linux.STATX = .{ .TYPE = true, .MODE = true, .INO = true, .SIZE = true, .ATIME = true, .MTIME = true };
        if (std.posix.system.statx(parent_fd, z.ptr, std.posix.AT.SYMLINK_NOFOLLOW, mask, &stx) != 0) {
            return std.posix.system._errno().*;
        }
        out.* = fromStatx(&stx);
        return 0;
    } else if (comptime builtin.os.tag.isDarwin()) {
        var st: std.posix.system.Stat = std.mem.zeroes(std.posix.system.Stat);
        if (std.posix.system.fstatat(parent_fd, z.ptr, &st, std.posix.AT.SYMLINK_NOFOLLOW) != 0) {
            return std.posix.system._errno().*;
        }
        out.* = fromDarwinStat(&st);
        return 0;
    } else {
        return @backingInt(std.posix.E.NOTSUP);
    }
}

pub fn statRootPath(out: *StatMeta) i32 {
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
        .btime_nsec = @intCast(st.birthtimespec.nsec),
        .mtime_sec = st.mtimespec.sec,
        .mtime_nsec = @intCast(st.mtimespec.nsec),
        .atime_sec = st.atimespec.sec,
        .atime_nsec = @intCast(st.atimespec.nsec),
    };
}
