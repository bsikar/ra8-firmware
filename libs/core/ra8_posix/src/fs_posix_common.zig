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
    if (value == 0) return t.k_ra8_ok;
    if (value == @backingInt(E.NOENT) or value == @backingInt(E.NOTDIR)) return t.k_ra8_err_not_found;
    if (value == @backingInt(E.EXIST)) return t.k_ra8_err_exists;
    if (value == @backingInt(E.NOSPC) or value == @backingInt(E.DQUOT) or
        value == @backingInt(E.MFILE) or value == @backingInt(E.NFILE))
    {
        return t.k_ra8_err_no_mem;
    }
    if (value == @backingInt(E.NOTEMPTY)) return t.k_ra8_err_not_empty;
    if (value == @backingInt(E.ACCES) or value == @backingInt(E.PERM) or
        value == @backingInt(E.LOOP))
    {
        return t.k_ra8_err_access_denied;
    }
    if (value == @backingInt(E.INVAL) or value == @backingInt(E.XDEV) or
        value == @backingInt(E.NAMETOOLONG) or value == @backingInt(E.ISDIR))
    {
        return t.k_ra8_err_invalid_arg;
    }
    if (value == @backingInt(E.FBIG) or value == @backingInt(E.OVERFLOW)) return t.k_ra8_err_invalid_size;
    if (value == @backingInt(E.BADF)) return t.k_ra8_err_invalid_state;
    if (value == @backingInt(E.BUSY)) return t.k_ra8_err_busy;
    if (@hasField(E, "NOTSUP") and value == @backingInt(E.NOTSUP)) return t.k_ra8_err_not_supported;
    if (@hasField(E, "OPNOTSUPP") and value == @backingInt(E.OPNOTSUPP)) return t.k_ra8_err_not_supported;
    return t.k_ra8_fail;
}

pub fn closeFd(fd: *c_int) t.Ra8Err {
    const value = fd.*;
    fd.* = -1;
    if (value < 0) return t.k_ra8_err_invalid_state;
    if (std.posix.system.close(value) != 0) return mapErrno(std.posix.system._errno().*);
    return t.k_ra8_ok;
}

pub fn closeFdPreserve(fd: *c_int, primary: t.Ra8Err) t.Ra8Err {
    const cleanup = closeFd(fd);
    return if (primary != t.k_ra8_ok) primary else cleanup;
}

pub fn rootAliasClassify(
    component: [*:0]const u8,
    target: [*]const u8,
    target_bytes: usize,
    out_alias: *t.PosixRootAlias,
) t.Ra8Err {
    out_alias.* = t.k_posix_root_alias_none;
    const comp = std.mem.span(component);
    var expected: ?[]const u8 = null;
    var classified: t.PosixRootAlias = t.k_posix_root_alias_none;
    if (std.mem.eql(u8, comp, "tmp")) {
        expected = "private/tmp";
        classified = t.k_posix_root_alias_tmp;
    } else if (std.mem.eql(u8, comp, "var")) {
        expected = "private/var";
        classified = t.k_posix_root_alias_var;
    }
    if (expected) |exp| {
        if (target_bytes == exp.len and std.mem.eql(u8, target[0..target_bytes], exp)) {
            out_alias.* = classified;
            return t.k_ra8_ok;
        }
    }
    return t.k_ra8_err_access_denied;
}

pub fn rootAliasVerify(
    parent_fd: c_int,
    component: [*:0]const u8,
    out_alias: *t.PosixRootAlias,
) t.Ra8Err {
    var parent_meta: sys.StatMeta = .{};
    var root_meta: sys.StatMeta = .{};
    out_alias.* = t.k_posix_root_alias_none;
    const p_err = sys.statFd(parent_fd, &parent_meta);
    if (p_err != 0) return mapErrno(p_err);
    const r_err = sys.statRootPath(&root_meta);
    if (r_err != 0) return mapErrno(r_err);
    if (parent_meta.dev != root_meta.dev or parent_meta.ino != root_meta.ino) {
        return t.k_ra8_err_access_denied;
    }
    var target: [t.k_posix_component_cap]u8 = undefined;
    const target_bytes = std.posix.system.readlinkat(parent_fd, component, &target, target.len);
    if (target_bytes < 0) return mapErrno(std.posix.system._errno().*);
    return rootAliasClassify(component, &target, @intCast(target_bytes), out_alias);
}

pub fn rootAliasOpen(root_fd: c_int, alias: t.PosixRootAlias, out_fd: *c_int) t.Ra8Err {
    out_fd.* = -1;
    const leaf: [*:0]const u8 = switch (alias) {
        t.k_posix_root_alias_tmp => "tmp",
        t.k_posix_root_alias_var => "var",
        else => return t.k_ra8_err_invalid_arg,
    };
    var private_fd = std.posix.system.openat(root_fd, "private", dir_open_flags);
    if (private_fd < 0) return mapErrno(std.posix.system._errno().*);

    const opened = std.posix.system.openat(private_fd, leaf, dir_open_flags);
    const saved_errno = std.posix.system._errno().*;
    const closed = closeFd(&private_fd);
    if (opened < 0) return mapErrno(saved_errno);
    if (closed != t.k_ra8_ok) {
        var owned = opened;
        return closeFdPreserve(&owned, closed);
    }
    out_fd.* = opened;
    return t.k_ra8_ok;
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
    if (reader == null or ctx == null) return t.k_ra8_err_null_ptr;
    TestReaderState.reader = reader;
    TestReaderState.ctx = ctx;
    return t.k_ra8_ok;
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
    while (attempt < t.k_posix_directory_read_retries) : (attempt += 1) {
        var read_errno: c_int = 0;
        const result = directoryReadOnce(fd, buffer, capacity, &read_errno);
        if (result >= 0) {
            if (@as(u64, @intCast(result)) > capacity) return t.k_ra8_err_invalid_state;
            out_bytes.* = @intCast(result);
            return t.k_ra8_ok;
        }
        if (read_errno != @backingInt(std.posix.E.INTR)) {
            return if (read_errno == 0) t.k_ra8_err_invalid_state else mapErrno(read_errno);
        }
    }
    return t.k_ra8_err_busy;
}

fn directoryDecode(
    bytes: [*]const u8,
    available: u32,
    out: *t.PosixDirectoryRecord,
) t.Ra8Err {
    if (comptime builtin.os.tag == .linux) {
        const minimum: u32 = t.k_posix_linux_name_offset + 1;
        if (available < minimum) return t.k_ra8_err_invalid_state;
        const record_bytes = std.mem.readInt(u16, bytes[t.k_posix_linux_reclen_offset..][0..2], .little);
        if (record_bytes < minimum or record_bytes > available) return t.k_ra8_err_invalid_state;
        if ((record_bytes & (t.k_posix_linux_record_align - 1)) != 0) return t.k_ra8_err_invalid_state;
        const name_slice = bytes[t.k_posix_linux_name_offset..record_bytes];
        const term = std.mem.indexOfScalar(u8, name_slice, 0) orelse return t.k_ra8_err_invalid_state;
        if (term == 0) return t.k_ra8_err_invalid_state;
        if (term >= t.k_posix_component_cap) return t.k_ra8_err_invalid_size;
        out.* = .{
            .name = @ptrCast(name_slice.ptr),
            .name_bytes = @intCast(term),
            .record_bytes = record_bytes,
        };
        return t.k_ra8_ok;
    } else if (comptime builtin.os.tag.isDarwin()) {
        const minimum: u32 = t.k_posix_darwin_name_offset + 1;
        if (available < minimum) return t.k_ra8_err_invalid_state;
        const record_bytes = std.mem.readInt(u16, bytes[t.k_posix_darwin_reclen_offset..][0..2], .little);
        const name_bytes = std.mem.readInt(u16, bytes[t.k_posix_darwin_namlen_offset..][0..2], .little);
        if (record_bytes < minimum or record_bytes > available) return t.k_ra8_err_invalid_state;
        if ((record_bytes & (t.k_posix_darwin_record_align - 1)) != 0) return t.k_ra8_err_invalid_state;
        const name_cap: u32 = record_bytes - t.k_posix_darwin_name_offset;
        if (name_bytes == 0 or @as(u32, name_bytes) >= name_cap) return t.k_ra8_err_invalid_state;
        if (name_bytes >= t.k_posix_component_cap) return t.k_ra8_err_invalid_size;
        const name_slice = bytes[t.k_posix_darwin_name_offset..][0 .. name_bytes + 1];
        if (name_slice[name_bytes] != 0) return t.k_ra8_err_invalid_state;
        if (std.mem.indexOfScalar(u8, name_slice[0..name_bytes], 0) != null) return t.k_ra8_err_invalid_state;
        out.* = .{
            .name = @ptrCast(name_slice.ptr),
            .name_bytes = name_bytes,
            .record_bytes = record_bytes,
        };
        return t.k_ra8_ok;
    } else {
        return t.k_ra8_err_not_supported;
    }
}

pub fn directoryNext(
    fd: c_int,
    reader_opt: ?*t.PosixDirectoryReader,
    out_opt: ?*t.PosixDirectoryRecord,
    out_end_opt: ?*bool,
) t.Ra8Err {
    const reader = reader_opt orelse return t.k_ra8_err_null_ptr;
    const out = out_opt orelse return t.k_ra8_err_null_ptr;
    const out_end = out_end_opt orelse return t.k_ra8_err_null_ptr;
    out_end.* = false;
    out.* = .{ .name = null, .name_bytes = 0, .record_bytes = 0 };
    if (fd < 0) return t.k_ra8_err_invalid_state;
    if (reader.valid_bytes > t.k_posix_directory_buffer_bytes) return t.k_ra8_err_invalid_state;
    if (reader.cursor > reader.valid_bytes) return t.k_ra8_err_invalid_state;
    if (reader.cursor == reader.valid_bytes) {
        var filled: u32 = 0;
        const status = directoryFill(fd, &reader.buffer, t.k_posix_directory_buffer_bytes, &filled);
        reader.cursor = 0;
        if (status != t.k_ra8_ok) {
            reader.valid_bytes = 0;
            return status;
        }
        reader.valid_bytes = filled;
        if (filled == 0) {
            out_end.* = true;
            return t.k_ra8_ok;
        }
    }
    var decoded: t.PosixDirectoryRecord = undefined;
    const available: u32 = reader.valid_bytes - reader.cursor;
    const dec_err = directoryDecode(reader.buffer[reader.cursor..].ptr, available, &decoded);
    if (dec_err != t.k_ra8_ok) return dec_err;
    reader.cursor += decoded.record_bytes;
    out.* = decoded;
    return t.k_ra8_ok;
}

pub fn timestamp(seconds: std.posix.system.time_t, nanoseconds: c_long) t.FsTimestamp {
    var portable: t.FsTimestamp = .{};
    var utc: sys.Tm = .{};
    if (nanoseconds < 0 or nanoseconds > t.k_posix_nanosecond_max) return portable;
    var sec = seconds;
    if (sys.gmtime_r(&sec, &utc) == null) return portable;
    const year: i64 = @as(i64, utc.tm_year) + t.k_posix_epoch_year_offset;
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
    while (i < t.k_fw_fs_path_cap) : (i += 1) {
        out[i] = path[i];
        if (path[i] == 0) return t.k_ra8_ok;
    }
    return t.k_ra8_err_invalid_size;
}

pub fn stagePath(destination: [*]const u8, id: u32, out: [*]u8) t.Ra8Err {
    var last_slash: u16 = 0;
    var length: u16 = 0;
    while (length < t.k_fw_fs_path_cap) : (length += 1) {
        if (destination[length] == 0) break;
        if (destination[length] == '/') last_slash = length;
    }
    if (length >= t.k_fw_fs_path_cap) return t.k_ra8_err_invalid_size;
    if (last_slash + t.k_posix_stage_leaf_span >= t.k_fw_fs_path_cap) return t.k_ra8_err_invalid_size;

    @memcpy(out[0 .. last_slash + 1], destination[0 .. last_slash + 1]);
    var cursor: usize = last_slash + 1;
    out[cursor] = 'T';
    out[cursor + 1] = 'X';
    cursor += 2;
    const digits = "0123456789abcdef";
    const masked = id & t.k_posix_transaction_id_mask;
    var i: u8 = 0;
    while (i < t.k_posix_stage_hex_digits) : (i += 1) {
        const shift: u5 = @intCast((t.k_posix_hex_last_digit - i) * t.k_posix_hex_nibble_bits);
        out[cursor + i] = digits[(masked >> shift) & t.k_posix_hex_nibble_mask];
    }
    cursor += t.k_posix_stage_hex_digits;
    out[cursor] = '.';
    out[cursor + 1] = 'T';
    out[cursor + 2] = 'M';
    out[cursor + 3] = 'P';
    out[cursor + 4] = 0;
    return t.k_ra8_ok;
}

test "mapErrno maps common POSIX errors and zero cleanly" {
    const E = std.posix.E;
    try std.testing.expectEqual(t.k_ra8_ok, mapErrno(0));
    try std.testing.expectEqual(t.k_ra8_err_not_found, mapErrno(@backingInt(E.NOENT)));
    try std.testing.expectEqual(t.k_ra8_err_exists, mapErrno(@backingInt(E.EXIST)));
    try std.testing.expectEqual(t.k_ra8_err_no_mem, mapErrno(@backingInt(E.NOSPC)));
    try std.testing.expectEqual(t.k_ra8_err_not_empty, mapErrno(@backingInt(E.NOTEMPTY)));
    try std.testing.expectEqual(t.k_ra8_err_access_denied, mapErrno(@backingInt(E.ACCES)));
    try std.testing.expectEqual(t.k_ra8_err_invalid_arg, mapErrno(@backingInt(E.INVAL)));
    try std.testing.expectEqual(t.k_ra8_err_invalid_state, mapErrno(@backingInt(E.BADF)));
    try std.testing.expectEqual(t.k_ra8_err_busy, mapErrno(@backingInt(E.BUSY)));
}

test "rootAliasClassify accepts only exact private/tmp and private/var targets" {
    var alias: t.PosixRootAlias = t.k_posix_root_alias_none;
    const tmp_target = "private/tmp";
    try std.testing.expectEqual(t.k_ra8_ok, rootAliasClassify("tmp", tmp_target.ptr, tmp_target.len, &alias));
    try std.testing.expectEqual(t.k_posix_root_alias_tmp, alias);

    const var_target = "private/var";
    try std.testing.expectEqual(t.k_ra8_ok, rootAliasClassify("var", var_target.ptr, var_target.len, &alias));
    try std.testing.expectEqual(t.k_posix_root_alias_var, alias);

    const bad_target = "private/etc";
    try std.testing.expectEqual(t.k_ra8_err_access_denied, rootAliasClassify("tmp", bad_target.ptr, bad_target.len, &alias));
    try std.testing.expectEqual(t.k_posix_root_alias_none, alias);
}

test "copyPath, stagePath, and timestamp handle boundaries and UTC conversion" {
    var dst: [t.k_fw_fs_path_cap]u8 = @splat(0);
    try std.testing.expectEqual(t.k_ra8_ok, copyPath(&dst, "/dir/file.bin"));
    try std.testing.expectEqualStrings("/dir/file.bin", std.mem.sliceTo(&dst, 0));

    var staged: [t.k_fw_fs_path_cap]u8 = @splat(0);
    try std.testing.expectEqual(t.k_ra8_ok, stagePath("/dir/file.bin", 0x12AB34, &staged));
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
    try std.testing.expectEqual(t.k_ra8_err_invalid_state, directoryDecode(&buf, t.k_posix_linux_name_offset, &rec));

    // Unaligned record length.
    std.mem.writeInt(u16, buf[t.k_posix_linux_reclen_offset..][0..2], 25, .little);
    buf[t.k_posix_linux_name_offset] = 'a';
    try std.testing.expectEqual(t.k_ra8_err_invalid_state, directoryDecode(&buf, buf.len, &rec));

    // Valid aligned 32-byte record with NUL-terminated name "note".
    @memset(&buf, 0);
    std.mem.writeInt(u16, buf[t.k_posix_linux_reclen_offset..][0..2], 32, .little);
    @memcpy(buf[t.k_posix_linux_name_offset .. t.k_posix_linux_name_offset + 4], "note");
    try std.testing.expectEqual(t.k_ra8_ok, directoryDecode(&buf, buf.len, &rec));
    try std.testing.expectEqual(@as(u16, 4), rec.name_bytes);
    try std.testing.expectEqual(@as(u32, 32), rec.record_bytes);
    try std.testing.expectEqualStrings("note", rec.name.?[0..rec.name_bytes]);
}
