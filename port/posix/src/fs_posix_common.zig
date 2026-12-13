//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Shared errno, descriptor, raw-directory, timestamp, and path helpers for
//! the hosted POSIX filesystem port (was fw_if_fs_posix_common.c).

const builtin = @import("builtin");
const std = @import("std");
const build_options = @import("build_options");
pub const c = @import("c");

pub const o_cloexec: c_int = if (@hasDecl(c, "O_CLOEXEC")) c.O_CLOEXEC else 0;
pub const o_nofollow: c_int = if (@hasDecl(c, "O_NOFOLLOW")) c.O_NOFOLLOW else 0;
pub const at_symlink_nofollow: c_int = if (@hasDecl(c, "AT_SYMLINK_NOFOLLOW")) c.AT_SYMLINK_NOFOLLOW else 0;

pub fn isReg(mode: c.mode_t) bool {
    return (mode & c.S_IFMT) == c.S_IFREG;
}

pub fn isDir(mode: c.mode_t) bool {
    return (mode & c.S_IFMT) == c.S_IFDIR;
}

pub fn isLnk(mode: c.mode_t) bool {
    return (mode & c.S_IFMT) == c.S_IFLNK;
}

pub fn mapErrno(value: c_int) c.ra8_err_t {
    return switch (value) {
        0 => c.k_ra8_ok,
        c.ENOENT, c.ENOTDIR => c.k_ra8_err_not_found,
        c.EEXIST => c.k_ra8_err_exists,
        c.ENOSPC, c.EDQUOT, c.EMFILE, c.ENFILE => c.k_ra8_err_no_mem,
        c.ENOTEMPTY => c.k_ra8_err_not_empty,
        c.EACCES, c.EPERM, c.ELOOP => c.k_ra8_err_access_denied,
        c.EINVAL, c.EXDEV, c.ENAMETOOLONG, c.EISDIR => c.k_ra8_err_invalid_arg,
        c.EFBIG, c.EOVERFLOW => c.k_ra8_err_invalid_size,
        c.EBADF => c.k_ra8_err_invalid_state,
        c.EBUSY => c.k_ra8_err_busy,
        else => blk: {
            if (@hasDecl(c, "ENOTSUP") and value == c.ENOTSUP) {
                break :blk c.k_ra8_err_not_supported;
            }
            break :blk c.k_ra8_fail;
        },
    };
}

pub fn closeFd(fd: *c_int) c.ra8_err_t {
    const value = fd.*;
    fd.* = -1;
    if (value < 0) return c.k_ra8_err_invalid_state;
    if (c.close(value) != 0) return mapErrno(std.c._errno().*);
    return c.k_ra8_ok;
}

pub fn closeFdPreserve(fd: *c_int, primary: c.ra8_err_t) c.ra8_err_t {
    const cleanup = closeFd(fd);
    return if (primary != c.k_ra8_ok) primary else cleanup;
}

pub fn rootAliasClassify(
    component: [*:0]const u8,
    target: [*]const u8,
    target_bytes: usize,
    out_alias: *c.posix_root_alias_t,
) c.ra8_err_t {
    out_alias.* = c.k_posix_root_alias_none;
    const comp = std.mem.span(component);
    var expected: ?[]const u8 = null;
    var classified: c.posix_root_alias_t = c.k_posix_root_alias_none;
    if (std.mem.eql(u8, comp, "tmp")) {
        expected = "private/tmp";
        classified = c.k_posix_root_alias_tmp;
    } else if (std.mem.eql(u8, comp, "var")) {
        expected = "private/var";
        classified = c.k_posix_root_alias_var;
    }
    if (expected) |exp| {
        if (target_bytes == exp.len and std.mem.eql(u8, target[0..target_bytes], exp)) {
            out_alias.* = classified;
            return c.k_ra8_ok;
        }
    }
    return c.k_ra8_err_access_denied;
}

pub fn rootAliasVerify(
    parent_fd: c_int,
    component: [*:0]const u8,
    out_alias: *c.posix_root_alias_t,
) c.ra8_err_t {
    var parent_meta: c.struct_stat = undefined;
    var root_meta: c.struct_stat = undefined;
    out_alias.* = c.k_posix_root_alias_none;
    if (c.fstat(parent_fd, &parent_meta) != 0) {
        return mapErrno(std.c._errno().*);
    }
    if (c.stat("/", &root_meta) != 0) {
        return mapErrno(std.c._errno().*);
    }
    if (parent_meta.st_dev != root_meta.st_dev or parent_meta.st_ino != root_meta.st_ino) {
        return c.k_ra8_err_access_denied;
    }
    var target: [c.k_posix_component_cap]u8 = undefined;
    const target_bytes = c.readlinkat(parent_fd, component, &target, target.len);
    if (target_bytes < 0) {
        return mapErrno(std.c._errno().*);
    }
    return rootAliasClassify(component, &target, @intCast(target_bytes), out_alias);
}

pub fn rootAliasOpen(root_fd: c_int, alias: c.posix_root_alias_t, out_fd: *c_int) c.ra8_err_t {
    out_fd.* = -1;
    const leaf: [*:0]const u8 = switch (alias) {
        c.k_posix_root_alias_tmp => "tmp",
        c.k_posix_root_alias_var => "var",
        else => return c.k_ra8_err_invalid_arg,
    };
    const flags = c.O_RDONLY | c.O_DIRECTORY | o_cloexec | o_nofollow;
    var private_fd = c.openat(root_fd, "private", flags);
    if (private_fd < 0) return mapErrno(std.c._errno().*);

    const opened = c.openat(private_fd, leaf, flags);
    const saved_errno = std.c._errno().*;
    const closed = closeFd(&private_fd);
    if (opened < 0) return mapErrno(saved_errno);
    if (closed != c.k_ra8_ok) {
        var owned = opened;
        return closeFdPreserve(&owned, closed);
    }
    out_fd.* = opened;
    return c.k_ra8_ok;
}

const TestReaderState = if (build_options.posix_test) struct {
    var reader: c.fw_fs_posix_test_dir_read_fn_t = null;
    var ctx: ?*anyopaque = null;
} else struct {};

pub fn setTestDirectoryReader(
    reader: c.fw_fs_posix_test_dir_read_fn_t,
    ctx: ?*anyopaque,
) c.ra8_err_t {
    if (!build_options.posix_test) unreachable;
    if (reader == null or ctx == null) return c.k_ra8_err_null_ptr;
    TestReaderState.reader = reader;
    TestReaderState.ctx = ctx;
    return c.k_ra8_ok;
}

fn directoryReadNative(
    fd: c_int,
    buffer: [*]u8,
    capacity: u32,
    out_errno: *c_int,
) i64 {
    if (comptime builtin.os.tag == .linux) {
        const res = c.syscall(@as(c_long, c.SYS_getdents64), fd, buffer, @as(usize, capacity));
        out_errno.* = if (res < 0) std.c._errno().* else 0;
        return @as(i64, res);
    } else if (comptime builtin.os.tag.isDarwin()) {
        var position: c.off_t = 0;
        const res = c.syscall(
            @as(c_long, c.SYS_getdirentries64),
            fd,
            @as([*c]u8, @ptrCast(buffer)),
            @as(usize, capacity),
            &position,
        );
        out_errno.* = if (res < 0) std.c._errno().* else 0;
        return @as(i64, res);
    } else {
        out_errno.* = c.ENOTSUP;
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

fn directoryFill(fd: c_int, buffer: [*]u8, capacity: u32, out_bytes: *u32) c.ra8_err_t {
    var attempt: u16 = 0;
    while (attempt < c.k_posix_directory_read_retries) : (attempt += 1) {
        var read_errno: c_int = 0;
        const result = directoryReadOnce(fd, buffer, capacity, &read_errno);
        if (result >= 0) {
            if (@as(u64, @intCast(result)) > capacity) return c.k_ra8_err_invalid_state;
            out_bytes.* = @intCast(result);
            return c.k_ra8_ok;
        }
        if (read_errno != c.EINTR) {
            return if (read_errno == 0) c.k_ra8_err_invalid_state else mapErrno(read_errno);
        }
    }
    return c.k_ra8_err_busy;
}

fn directoryDecode(
    bytes: [*]const u8,
    available: u32,
    out: *c.posix_directory_record_t,
) c.ra8_err_t {
    if (comptime builtin.os.tag == .linux) {
        const minimum: u32 = c.k_posix_linux_name_offset + 1;
        if (available < minimum) return c.k_ra8_err_invalid_state;
        const record_bytes = std.mem.readInt(u16, bytes[c.k_posix_linux_reclen_offset..][0..2], .little);
        if (record_bytes < minimum or record_bytes > available) return c.k_ra8_err_invalid_state;
        if ((record_bytes & (c.k_posix_linux_record_align - 1)) != 0) return c.k_ra8_err_invalid_state;
        const name_slice = bytes[c.k_posix_linux_name_offset..record_bytes];
        const term = std.mem.indexOfScalar(u8, name_slice, 0) orelse return c.k_ra8_err_invalid_state;
        if (term == 0) return c.k_ra8_err_invalid_state;
        if (term >= c.k_posix_component_cap) return c.k_ra8_err_invalid_size;
        out.* = .{
            .name = @ptrCast(name_slice.ptr),
            .name_bytes = @intCast(term),
            .record_bytes = record_bytes,
        };
        return c.k_ra8_ok;
    } else if (comptime builtin.os.tag.isDarwin()) {
        const minimum: u32 = c.k_posix_darwin_name_offset + 1;
        if (available < minimum) return c.k_ra8_err_invalid_state;
        const record_bytes = std.mem.readInt(u16, bytes[c.k_posix_darwin_reclen_offset..][0..2], .little);
        const name_bytes = std.mem.readInt(u16, bytes[c.k_posix_darwin_namlen_offset..][0..2], .little);
        if (record_bytes < minimum or record_bytes > available) return c.k_ra8_err_invalid_state;
        if ((record_bytes & (c.k_posix_darwin_record_align - 1)) != 0) return c.k_ra8_err_invalid_state;
        const name_cap: u32 = record_bytes - c.k_posix_darwin_name_offset;
        if (name_bytes == 0 or @as(u32, name_bytes) >= name_cap) return c.k_ra8_err_invalid_state;
        if (name_bytes >= c.k_posix_component_cap) return c.k_ra8_err_invalid_size;
        const name_slice = bytes[c.k_posix_darwin_name_offset..][0 .. name_bytes + 1];
        if (name_slice[name_bytes] != 0) return c.k_ra8_err_invalid_state;
        if (std.mem.indexOfScalar(u8, name_slice[0..name_bytes], 0) != null) return c.k_ra8_err_invalid_state;
        out.* = .{
            .name = @ptrCast(name_slice.ptr),
            .name_bytes = name_bytes,
            .record_bytes = record_bytes,
        };
        return c.k_ra8_ok;
    } else {
        return c.k_ra8_err_not_supported;
    }
}

pub fn directoryNext(
    fd: c_int,
    reader_opt: ?*c.posix_directory_reader_t,
    out_opt: ?*c.posix_directory_record_t,
    out_end_opt: ?*bool,
) c.ra8_err_t {
    const reader = reader_opt orelse return c.k_ra8_err_null_ptr;
    const out = out_opt orelse return c.k_ra8_err_null_ptr;
    const out_end = out_end_opt orelse return c.k_ra8_err_null_ptr;
    out_end.* = false;
    out.* = .{ .name = null, .name_bytes = 0, .record_bytes = 0 };
    if (fd < 0) return c.k_ra8_err_invalid_state;
    if (reader.valid_bytes > c.k_posix_directory_buffer_bytes) return c.k_ra8_err_invalid_state;
    if (reader.cursor > reader.valid_bytes) return c.k_ra8_err_invalid_state;
    if (reader.cursor == reader.valid_bytes) {
        var filled: u32 = 0;
        const status = directoryFill(fd, &reader.buffer, c.k_posix_directory_buffer_bytes, &filled);
        reader.cursor = 0;
        if (status != c.k_ra8_ok) {
            reader.valid_bytes = 0;
            return status;
        }
        reader.valid_bytes = filled;
        if (filled == 0) {
            out_end.* = true;
            return c.k_ra8_ok;
        }
    }
    var decoded: c.posix_directory_record_t = undefined;
    const available: u32 = reader.valid_bytes - reader.cursor;
    const dec_err = directoryDecode(reader.buffer[reader.cursor..].ptr, available, &decoded);
    if (dec_err != c.k_ra8_ok) return dec_err;
    reader.cursor += decoded.record_bytes;
    out.* = decoded;
    return c.k_ra8_ok;
}

pub fn timestamp(seconds: c.time_t, nanoseconds: c_long) c.fw_fs_timestamp_t {
    var portable: c.fw_fs_timestamp_t = std.mem.zeroes(c.fw_fs_timestamp_t);
    var utc: c.struct_tm = undefined;
    if (nanoseconds < 0 or nanoseconds > c.k_posix_nanosecond_max) return portable;
    var sec = seconds;
    if (c.gmtime_r(&sec, &utc) == null) return portable;
    const year: i64 = @as(i64, utc.tm_year) + c.k_posix_epoch_year_offset;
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

pub fn copyPath(out: [*]u8, path: [*]const u8) c.ra8_err_t {
    var i: u16 = 0;
    while (i < c.k_fw_fs_path_cap) : (i += 1) {
        out[i] = path[i];
        if (path[i] == 0) return c.k_ra8_ok;
    }
    return c.k_ra8_err_invalid_size;
}

pub fn stagePath(destination: [*]const u8, id: u32, out: [*]u8) c.ra8_err_t {
    var last_slash: u16 = 0;
    var length: u16 = 0;
    while (length < c.k_fw_fs_path_cap) : (length += 1) {
        if (destination[length] == 0) break;
        if (destination[length] == '/') last_slash = length;
    }
    if (length >= c.k_fw_fs_path_cap) return c.k_ra8_err_invalid_size;
    if (last_slash + c.k_posix_stage_leaf_span >= c.k_fw_fs_path_cap) return c.k_ra8_err_invalid_size;

    @memcpy(out[0 .. last_slash + 1], destination[0 .. last_slash + 1]);
    var cursor: usize = last_slash + 1;
    out[cursor] = 'T';
    out[cursor + 1] = 'X';
    cursor += 2;
    const digits = "0123456789abcdef";
    const masked = id & c.k_posix_transaction_id_mask;
    var i: u8 = 0;
    while (i < c.k_posix_stage_hex_digits) : (i += 1) {
        const shift: u5 = @intCast((c.k_posix_hex_last_digit - i) * c.k_posix_hex_nibble_bits);
        out[cursor + i] = digits[(masked >> shift) & c.k_posix_hex_nibble_mask];
    }
    cursor += c.k_posix_stage_hex_digits;
    out[cursor] = '.';
    out[cursor + 1] = 'T';
    out[cursor + 2] = 'M';
    out[cursor + 3] = 'P';
    out[cursor + 4] = 0;
    return c.k_ra8_ok;
}
