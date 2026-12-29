//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared errno, descriptor, raw-directory, timestamp, and path helpers for
//! the hosted POSIX filesystem port.

const builtin = @import("builtin");
const std = @import("std");
const build_options = @import("build_options");
pub const t = @import("posix_types.zig");
pub const sys = @import("posix_sys.zig");

pub const dir_open_flags: std.posix.O = .{
    .ACCMODE = .RDONLY,
    .DIRECTORY = true,
    .CLOEXEC = true,
    .NOFOLLOW = true,
};

pub fn isReg(mode: u32) bool {
    return (mode & std.posix.S.IFMT) == std.posix.S.IFREG;
}

pub fn isDir(mode: u32) bool {
    return (mode & std.posix.S.IFMT) == std.posix.S.IFDIR;
}

pub fn isLnk(mode: u32) bool {
    return (mode & std.posix.S.IFMT) == std.posix.S.IFLNK;
}

pub fn mapErrno(value: c_int) t.Ra8Err {
    const E = std.posix.E;
    if (value == 0) return t.ra8_ok;
    if (value == @backingInt(E.NOENT) or value == @backingInt(E.NOTDIR)) return t.ra8_err_not_found;
    if (value == @backingInt(E.EXIST)) return t.ra8_err_exists;
    if (value == @backingInt(E.NOSPC) or value == @backingInt(E.DQUOT) or
        value == @backingInt(E.MFILE) or value == @backingInt(E.NFILE))
    {
        return t.ra8_err_no_mem;
    }
    if (value == @backingInt(E.NOTEMPTY)) return t.ra8_err_not_empty;
    if (value == @backingInt(E.ACCES) or value == @backingInt(E.PERM) or
        value == @backingInt(E.LOOP))
    {
        return t.ra8_err_access_denied;
    }
    if (value == @backingInt(E.INVAL) or value == @backingInt(E.XDEV) or
        value == @backingInt(E.NAMETOOLONG) or value == @backingInt(E.ISDIR))
    {
        return t.ra8_err_invalid_arg;
    }
    if (value == @backingInt(E.FBIG) or value == @backingInt(E.OVERFLOW)) return t.ra8_err_invalid_size;
    if (value == @backingInt(E.BADF)) return t.ra8_err_invalid_state;
    if (value == @backingInt(E.BUSY)) return t.ra8_err_busy;
    if (@hasField(E, "NOTSUP") and value == @backingInt(E.NOTSUP)) return t.ra8_err_not_supported;
    if (@hasField(E, "OPNOTSUPP") and value == @backingInt(E.OPNOTSUPP)) return t.ra8_err_not_supported;
    return t.ra8_fail;
}

pub const CloseHook = *const fn (fd: c_int) c_int;
var s_close_hook: ?CloseHook = null;

pub fn setCloseHook(hook: ?CloseHook) void {
    s_close_hook = hook;
}

pub fn closeFd(fd: *c_int) t.Ra8Err {
    const value = fd.*;
    fd.* = -1;
    if (value < 0) return t.ra8_err_invalid_state;
    const rc = if (s_close_hook) |hook| hook(value) else std.posix.system.close(value);
    if (rc != 0) return mapErrno(std.posix.system._errno().*);
    return t.ra8_ok;
}

pub fn closeFdPreserve(fd: *c_int, primary: t.Ra8Err) t.Ra8Err {
    const cleanup = closeFd(fd);
    return if (primary != t.ra8_ok) primary else cleanup;
}

pub fn rootAliasClassify(
    component: [*:0]const u8,
    target: [*]const u8,
    target_bytes: usize,
    out_alias: *t.PosixRootAlias,
) t.Ra8Err {
    out_alias.* = t.posix_root_alias_none;
    const comp = std.mem.span(component);
    var expected: ?[]const u8 = null;
    var classified: t.PosixRootAlias = t.posix_root_alias_none;
    if (std.mem.eql(u8, comp, "tmp")) {
        expected = "private/tmp";
        classified = t.posix_root_alias_tmp;
    } else if (std.mem.eql(u8, comp, "var")) {
        expected = "private/var";
        classified = t.posix_root_alias_var;
    }
    if (expected) |exp| {
        if (target_bytes == exp.len and std.mem.eql(u8, target[0..target_bytes], exp)) {
            out_alias.* = classified;
            return t.ra8_ok;
        }
    }
    return t.ra8_err_access_denied;
}

pub fn rootAliasVerify(
    parent_fd: c_int,
    component: [*:0]const u8,
    out_alias: *t.PosixRootAlias,
) t.Ra8Err {
    var parent_meta: sys.StatMeta = .{};
    var root_meta: sys.StatMeta = .{};
    out_alias.* = t.posix_root_alias_none;
    const p_err = sys.statFd(parent_fd, &parent_meta);
    if (p_err != 0) return mapErrno(p_err);
    const r_err = sys.statRootPath(&root_meta);
    if (r_err != 0) return mapErrno(r_err);
    if (parent_meta.dev != root_meta.dev or parent_meta.ino != root_meta.ino) {
        return t.ra8_err_access_denied;
    }
    var target: [t.posix_component_cap]u8 = undefined;
    const target_bytes = std.posix.system.readlinkat(parent_fd, component, &target, target.len);
    if (target_bytes < 0) return mapErrno(std.posix.system._errno().*);
    return rootAliasClassify(component, &target, @intCast(target_bytes), out_alias);
}

pub fn rootAliasOpen(root_fd: c_int, alias: t.PosixRootAlias, out_fd: *c_int) t.Ra8Err {
    out_fd.* = -1;
    const leaf: [*:0]const u8 = switch (alias) {
        t.posix_root_alias_tmp => "tmp",
        t.posix_root_alias_var => "var",
        else => return t.ra8_err_invalid_arg,
    };
    var private_fd = std.posix.system.openat(root_fd, "private", dir_open_flags);
    if (private_fd < 0) return mapErrno(std.posix.system._errno().*);

    const opened = std.posix.system.openat(private_fd, leaf, dir_open_flags);
    const saved_errno = std.posix.system._errno().*;
    const closed = closeFd(&private_fd);
    if (opened < 0) return mapErrno(saved_errno);
    if (closed != t.ra8_ok) {
        var owned = opened;
        return closeFdPreserve(&owned, closed);
    }
    out_fd.* = opened;
    return t.ra8_ok;
}

const TestReaderState = if (build_options.posix_test) struct {
    var reader: t.FsPosixTestDirReadFn = null;
    var ctx: ?*anyopaque = null;
} else struct {};

pub fn setTestDirectoryReader(
    reader: t.FsPosixTestDirReadFn,
    ctx: ?*anyopaque,
) t.Ra8Err {
    if (!build_options.posix_test and !builtin.is_test) @compileError("setTestDirectoryReader is test-only");
    if (!build_options.posix_test) unreachable;
    if (reader == null or ctx == null) return t.ra8_err_null_ptr;
    TestReaderState.reader = reader;
    TestReaderState.ctx = ctx;
    return t.ra8_ok;
}

fn directoryReadNative(
    fd: c_int,
    buffer: [*]u8,
    capacity: u32,
    out_errno: *c_int,
) i64 {
    if (comptime builtin.os.tag == .linux) {
        const res = sys.syscall(@as(c_long, @backingInt(std.posix.SYS.getdents64)), fd, buffer, @as(usize, capacity));
        out_errno.* = if (res < 0) std.posix.system._errno().* else 0;
        return @as(i64, res);
    } else if (comptime builtin.os.tag.isDarwin()) {
        var position: i64 = 0;
        const res = sys.__getdirentries64(fd, buffer, @as(usize, capacity), &position);
        out_errno.* = if (res < 0) std.posix.system._errno().* else 0;
        return @as(i64, res);
    } else {
        out_errno.* = @backingInt(std.posix.E.NOTSUP);
        return -1;
    }
}

fn directoryReadOnce(fd: c_int, buffer: [*]u8, capacity: u32, out_errno: *c_int) i64 {
    if (comptime build_options.posix_test) {
        if (TestReaderState.reader) |rdr| {
            return rdr(TestReaderState.ctx, fd, buffer, capacity, out_errno);
        }
    }
    return directoryReadNative(fd, buffer, capacity, out_errno);
}

fn directoryFill(fd: c_int, buffer: [*]u8, capacity: u32, out_bytes: *u32) t.Ra8Err {
    var attempt: u16 = 0;
    while (attempt < t.posix_directory_read_retries) : (attempt += 1) {
        var read_errno: c_int = 0;
        const result = directoryReadOnce(fd, buffer, capacity, &read_errno);
        if (result >= 0) {
            if (@as(u64, @intCast(result)) > capacity) return t.ra8_err_invalid_state;
            out_bytes.* = @intCast(result);
            return t.ra8_ok;
        }
        if (read_errno != @backingInt(std.posix.E.INTR)) {
            return if (read_errno == 0) t.ra8_err_invalid_state else mapErrno(read_errno);
        }
    }
    return t.ra8_err_busy;
}

fn directoryDecode(
    bytes: [*]const u8,
    available: u32,
    out: *t.PosixDirectoryRecord,
) t.Ra8Err {
    if (comptime builtin.os.tag == .linux) {
        const minimum: u32 = t.posix_linux_name_offset + 1;
        if (available < minimum) return t.ra8_err_invalid_state;
        const record_bytes = std.mem.readInt(u16, bytes[t.posix_linux_reclen_offset..][0..2], .little);
        if (record_bytes < minimum or record_bytes > available) return t.ra8_err_invalid_state;
        if ((record_bytes & (t.posix_linux_record_align - 1)) != 0) return t.ra8_err_invalid_state;
        const name_slice = bytes[t.posix_linux_name_offset..record_bytes];
        const term = std.mem.indexOfScalar(u8, name_slice, 0) orelse return t.ra8_err_invalid_state;
        if (term == 0) return t.ra8_err_invalid_state;
        if (term >= t.posix_component_cap) return t.ra8_err_invalid_size;
        out.* = .{
            .name = @ptrCast(name_slice.ptr),
            .name_bytes = @intCast(term),
            .record_bytes = record_bytes,
        };
        return t.ra8_ok;
    } else if (comptime builtin.os.tag.isDarwin()) {
        const minimum: u32 = t.posix_darwin_name_offset + 1;
        if (available < minimum) return t.ra8_err_invalid_state;
        const record_bytes = std.mem.readInt(u16, bytes[t.posix_darwin_reclen_offset..][0..2], .little);
        const name_bytes = std.mem.readInt(u16, bytes[t.posix_darwin_namlen_offset..][0..2], .little);
        if (record_bytes < minimum or record_bytes > available) return t.ra8_err_invalid_state;
        if ((record_bytes & (t.posix_darwin_record_align - 1)) != 0) return t.ra8_err_invalid_state;
        const name_cap: u32 = record_bytes - t.posix_darwin_name_offset;
        if (name_bytes == 0 or @as(u32, name_bytes) >= name_cap) return t.ra8_err_invalid_state;
        if (name_bytes >= t.posix_component_cap) return t.ra8_err_invalid_size;
        const name_slice = bytes[t.posix_darwin_name_offset..][0 .. name_bytes + 1];
        if (name_slice[name_bytes] != 0) return t.ra8_err_invalid_state;
        if (std.mem.indexOfScalar(u8, name_slice[0..name_bytes], 0) != null) return t.ra8_err_invalid_state;
        out.* = .{
            .name = @ptrCast(name_slice.ptr),
            .name_bytes = name_bytes,
            .record_bytes = record_bytes,
        };
        return t.ra8_ok;
    } else {
        return t.ra8_err_not_supported;
    }
}

pub fn directoryNext(
    fd: c_int,
    reader_opt: ?*t.PosixDirectoryReader,
    out_opt: ?*t.PosixDirectoryRecord,
    out_end_opt: ?*bool,
) t.Ra8Err {
    const reader = reader_opt orelse return t.ra8_err_null_ptr;
    const out = out_opt orelse return t.ra8_err_null_ptr;
    const out_end = out_end_opt orelse return t.ra8_err_null_ptr;
    out_end.* = false;
    out.* = .{ .name = null, .name_bytes = 0, .record_bytes = 0 };
    if (fd < 0) return t.ra8_err_invalid_state;
    if (reader.valid_bytes > t.posix_directory_buffer_bytes) return t.ra8_err_invalid_state;
    if (reader.cursor > reader.valid_bytes) return t.ra8_err_invalid_state;
    if (reader.cursor == reader.valid_bytes) {
        var filled: u32 = 0;
        const status = directoryFill(fd, &reader.buffer, t.posix_directory_buffer_bytes, &filled);
        reader.cursor = 0;
        if (status != t.ra8_ok) {
            reader.valid_bytes = 0;
            return status;
        }
        reader.valid_bytes = filled;
        if (filled == 0) {
            out_end.* = true;
            return t.ra8_ok;
        }
    }
    var decoded: t.PosixDirectoryRecord = undefined;
    const available: u32 = reader.valid_bytes - reader.cursor;
    const dec_err = directoryDecode(reader.buffer[reader.cursor..].ptr, available, &decoded);
    if (dec_err != t.ra8_ok) return dec_err;
    reader.cursor += decoded.record_bytes;
    out.* = decoded;
    return t.ra8_ok;
}

pub fn timestamp(seconds: std.posix.system.time_t, nanoseconds: c_long) t.FsTimestamp {
    var portable: t.FsTimestamp = .{};
    var utc: sys.Tm = .{};
    if (nanoseconds < 0 or nanoseconds > t.posix_nanosecond_max) return portable;
    var sec = seconds;
    if (sys.gmtime_r(&sec, &utc) == null) return portable;
    const year: i64 = @as(i64, utc.tm_year) + t.posix_epoch_year_offset;
    if (year < 0 or year > std.math.maxInt(u16)) return portable;
    portable.value.nanosecond = @intCast(nanoseconds);
    portable.value.year = @intCast(year);
    portable.value.utc_offset_min = 0;
    portable.value.month = @intCast(utc.tm_mon + 1);
    portable.value.day = @intCast(utc.tm_mday);
    portable.value.hour = @intCast(utc.tm_hour);
    portable.value.minute = @intCast(utc.tm_min);
    portable.value.second = @intCast(utc.tm_sec);
    portable.valid = true;
    portable.utc_offset_valid = true;
    return portable;
}

pub fn copyPath(out: [*]u8, path: [*]const u8) t.Ra8Err {
    var i: u16 = 0;
    while (i < t.fw_fs_path_cap) : (i += 1) {
        out[i] = path[i];
        if (path[i] == 0) return t.ra8_ok;
    }
    return t.ra8_err_invalid_size;
}

pub fn stagePath(destination: [*]const u8, id: u32, out: [*]u8) t.Ra8Err {
    var last_slash: u16 = 0;
    var length: u16 = 0;
    while (length < t.fw_fs_path_cap) : (length += 1) {
        if (destination[length] == 0) break;
        if (destination[length] == '/') last_slash = length;
    }
    if (length >= t.fw_fs_path_cap) return t.ra8_err_invalid_size;
    if (last_slash + t.posix_stage_leaf_span >= t.fw_fs_path_cap) return t.ra8_err_invalid_size;

    @memcpy(out[0 .. last_slash + 1], destination[0 .. last_slash + 1]);
    var cursor: usize = last_slash + 1;
    out[cursor] = 'T';
    out[cursor + 1] = 'X';
    cursor += 2;
    const digits = "0123456789abcdef";
    const masked = id & t.posix_transaction_id_mask;
    var i: u8 = 0;
    while (i < t.posix_stage_hex_digits) : (i += 1) {
        const shift: u5 = @intCast((t.posix_hex_last_digit - i) * t.posix_hex_nibble_bits);
        out[cursor + i] = digits[(masked >> shift) & t.posix_hex_nibble_mask];
    }
    cursor += t.posix_stage_hex_digits;
    out[cursor] = '.';
    out[cursor + 1] = 'T';
    out[cursor + 2] = 'M';
    out[cursor + 3] = 'P';
    out[cursor + 4] = 0;
    return t.ra8_ok;
}

test "mapErrno maps common POSIX errors and zero cleanly" {
    const E = std.posix.E;
    try std.testing.expectEqual(t.ra8_ok, mapErrno(0));
    try std.testing.expectEqual(t.ra8_err_not_found, mapErrno(@backingInt(E.NOENT)));
    try std.testing.expectEqual(t.ra8_err_exists, mapErrno(@backingInt(E.EXIST)));
    try std.testing.expectEqual(t.ra8_err_no_mem, mapErrno(@backingInt(E.NOSPC)));
    try std.testing.expectEqual(t.ra8_err_not_empty, mapErrno(@backingInt(E.NOTEMPTY)));
    try std.testing.expectEqual(t.ra8_err_access_denied, mapErrno(@backingInt(E.ACCES)));
    try std.testing.expectEqual(t.ra8_err_invalid_arg, mapErrno(@backingInt(E.INVAL)));
    try std.testing.expectEqual(t.ra8_err_invalid_state, mapErrno(@backingInt(E.BADF)));
    try std.testing.expectEqual(t.ra8_err_busy, mapErrno(@backingInt(E.BUSY)));
}

test "rootAliasClassify accepts only exact private/tmp and private/var targets" {
    var alias: t.PosixRootAlias = t.posix_root_alias_none;
    const tmp_target = "private/tmp";
    try std.testing.expectEqual(t.ra8_ok, rootAliasClassify("tmp", tmp_target.ptr, tmp_target.len, &alias));
    try std.testing.expectEqual(t.posix_root_alias_tmp, alias);

    const var_target = "private/var";
    try std.testing.expectEqual(t.ra8_ok, rootAliasClassify("var", var_target.ptr, var_target.len, &alias));
    try std.testing.expectEqual(t.posix_root_alias_var, alias);

    const bad_target = "private/etc";
    try std.testing.expectEqual(t.ra8_err_access_denied, rootAliasClassify("tmp", bad_target.ptr, bad_target.len, &alias));
    try std.testing.expectEqual(t.posix_root_alias_none, alias);
}

test "copyPath, stagePath, and timestamp handle boundaries and UTC conversion" {
    var dst: [t.fw_fs_path_cap]u8 = @splat(0);
    try std.testing.expectEqual(t.ra8_ok, copyPath(&dst, "/dir/file.bin"));
    try std.testing.expectEqualStrings("/dir/file.bin", std.mem.sliceTo(&dst, 0));

    var staged: [t.fw_fs_path_cap]u8 = @splat(0);
    try std.testing.expectEqual(t.ra8_ok, stagePath("/dir/file.bin", 0x12AB34, &staged));
    try std.testing.expectEqualStrings("/dir/TX12ab34.TMP", std.mem.sliceTo(&staged, 0));

    const bad_ts = timestamp(0, -1);
    try std.testing.expect(!bad_ts.valid);
    const epoch = timestamp(0, 123_456);
    try std.testing.expect(epoch.valid);
    try std.testing.expectEqual(@as(u16, 1970), epoch.value.year);
    try std.testing.expectEqual(@as(u8, 1), epoch.value.month);
    try std.testing.expectEqual(@as(u8, 1), epoch.value.day);
    try std.testing.expectEqual(@as(u32, 123_456), epoch.value.nanosecond);
}

test "directoryDecode parses valid linux getdents64 records and rejects malformed frames" {
    if (comptime builtin.os.tag != .linux) return;
    var buf: [32]u8 = @splat(0);
    var rec: t.PosixDirectoryRecord = undefined;

    // Too small available buffer.
    try std.testing.expectEqual(t.ra8_err_invalid_state, directoryDecode(&buf, t.posix_linux_name_offset, &rec));

    // Unaligned record length.
    std.mem.writeInt(u16, buf[t.posix_linux_reclen_offset..][0..2], 25, .little);
    buf[t.posix_linux_name_offset] = 'a';
    try std.testing.expectEqual(t.ra8_err_invalid_state, directoryDecode(&buf, buf.len, &rec));

    // Valid aligned 32-byte record with NUL-terminated name "note".
    @memset(&buf, 0);
    std.mem.writeInt(u16, buf[t.posix_linux_reclen_offset..][0..2], 32, .little);
    @memcpy(buf[t.posix_linux_name_offset .. t.posix_linux_name_offset + 4], "note");
    try std.testing.expectEqual(t.ra8_ok, directoryDecode(&buf, buf.len, &rec));
    try std.testing.expectEqual(@as(u16, 4), rec.name_bytes);
    try std.testing.expectEqual(@as(u32, 32), rec.record_bytes);
    try std.testing.expectEqualStrings("note", rec.name.?[0..rec.name_bytes]);
}

test "pure-Zig gmtime_r matches UTC calendar fields across epoch, leap, and negative dates" {
    const Case = struct {
        sec: i64,
        year: c_int,
        mon: c_int,
        mday: c_int,
        hour: c_int,
        min: c_int,
        tsec: c_int,
        wday: c_int,
        yday: c_int,
    };
    const cases = [_]Case{
        // 1970-01-01 00:00:00 Thu
        .{ .sec = 0, .year = 70, .mon = 0, .mday = 1, .hour = 0, .min = 0, .tsec = 0, .wday = 4, .yday = 0 },
        // 1969-12-31 23:59:59 Wed
        .{ .sec = -1, .year = 69, .mon = 11, .mday = 31, .hour = 23, .min = 59, .tsec = 59, .wday = 3, .yday = 364 },
        // 1968-02-29 12:00:00 Thu (pre-epoch leap day)
        .{ .sec = -58_017_600, .year = 68, .mon = 1, .mday = 29, .hour = 12, .min = 0, .tsec = 0, .wday = 4, .yday = 59 },
        // 2000-02-29 12:34:56 Tue (400-year leap day)
        .{ .sec = 951_827_696, .year = 100, .mon = 1, .mday = 29, .hour = 12, .min = 34, .tsec = 56, .wday = 2, .yday = 59 },
        // 2021-06-05 20:28:26 Sat
        .{ .sec = 1_622_924_906, .year = 121, .mon = 5, .mday = 5, .hour = 20, .min = 28, .tsec = 26, .wday = 6, .yday = 155 },
        // 2038-01-19 03:14:07 Tue
        .{ .sec = 2_147_483_647, .year = 138, .mon = 0, .mday = 19, .hour = 3, .min = 14, .tsec = 7, .wday = 2, .yday = 18 },
        // 2100-03-01 00:00:00 Mon (non-leap century)
        .{ .sec = 4_107_542_400, .year = 200, .mon = 2, .mday = 1, .hour = 0, .min = 0, .tsec = 0, .wday = 1, .yday = 59 },
    };
    for (cases) |c| {
        if (@bitSizeOf(std.posix.system.time_t) < 64 and
            (c.sec < std.math.minInt(std.posix.system.time_t) or c.sec > std.math.maxInt(std.posix.system.time_t)))
        {
            continue;
        }
        const tval: std.posix.system.time_t = @intCast(c.sec);
        var out: sys.Tm = .{ .tm_isdst = 1, .tm_gmtoff = 3600 };
        const ptr = sys.gmtime_r(&tval, &out);
        try std.testing.expect(ptr != null);
        try std.testing.expectEqual(&out, ptr.?);
        try std.testing.expectEqual(c.year, out.tm_year);
        try std.testing.expectEqual(c.mon, out.tm_mon);
        try std.testing.expectEqual(c.mday, out.tm_mday);
        try std.testing.expectEqual(c.hour, out.tm_hour);
        try std.testing.expectEqual(c.min, out.tm_min);
        try std.testing.expectEqual(c.tsec, out.tm_sec);
        try std.testing.expectEqual(c.wday, out.tm_wday);
        try std.testing.expectEqual(c.yday, out.tm_yday);
        try std.testing.expectEqual(@as(c_int, 0), out.tm_isdst);
        try std.testing.expectEqual(@as(c_long, 0), out.tm_gmtoff);
        try std.testing.expectEqual(@as(?[*:0]const u8, null), out.tm_zone);
    }

    if (@bitSizeOf(std.posix.system.time_t) >= 64) {
        const hi: std.posix.system.time_t = std.math.maxInt(std.posix.system.time_t);
        const lo: std.posix.system.time_t = std.math.minInt(std.posix.system.time_t);
        var out: sys.Tm = .{};
        try std.testing.expectEqual(@as(?*sys.Tm, null), sys.gmtime_r(&hi, &out));
        try std.testing.expectEqual(@as(?*sys.Tm, null), sys.gmtime_r(&lo, &out));
    }
}
