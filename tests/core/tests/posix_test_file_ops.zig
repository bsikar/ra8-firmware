//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig POSIX `Ra8TestFile*` helpers (split from `posix_test_helpers.zig`).

const std = @import("std");
const sys = @import("posix_syscalls.zig");

const Mode = sys.Mode;
const Off = sys.Off;
const PosixStat = sys.PosixStat;
const EINTR = sys.EINTR;
const ENOENT = sys.ENOENT;
const EEXIST = sys.EEXIST;
const O_RDONLY = sys.O_RDONLY;
const O_WRONLY = sys.O_WRONLY;
const O_CREAT = sys.O_CREAT;
const O_EXCL = sys.O_EXCL;
const O_NONBLOCK = sys.O_NONBLOCK;
const O_DIRECTORY = sys.O_DIRECTORY;
const O_NOFOLLOW = sys.O_NOFOLLOW;
const O_CLOEXEC = sys.O_CLOEXEC;
const AT_SYMLINK_NOFOLLOW = sys.AT_SYMLINK_NOFOLLOW;
const S_IFMT = sys.S_IFMT;
const S_IFREG = sys.S_IFREG;
const __errno_location = sys.__errno_location;
const open = sys.open;
const openat = sys.openat;
const fstat = sys.fstat;
const fstatat = sys.fstatat;
const pread = sys.pread;
const pwrite = sys.pwrite;
const fsync = sys.fsync;
const renameat = sys.renameat;
const unlinkat = sys.unlinkat;
const close = sys.close;
// ---- Pure-Zig POSIX test file helpers --------------
pub const ra8_test_file_path_cap: usize = 4096;
pub const ra8_test_file_leaf_cap: usize = 240;
pub const ra8_test_file_temp_cap: usize = 256;
pub const ra8_test_file_retry_limit: usize = 16;
pub const ra8_test_file_temp_attempts: usize = 16;

pub const Ra8TestFileStatus = u8;
pub const ra8_test_file_ok: Ra8TestFileStatus = 0;
pub const ra8_test_file_invalid: Ra8TestFileStatus = 1;
pub const ra8_test_file_capacity: Ra8TestFileStatus = 2;
pub const ra8_test_file_nonregular: Ra8TestFileStatus = 3;
pub const ra8_test_file_short: Ra8TestFileStatus = 4;
pub const ra8_test_file_changed: Ra8TestFileStatus = 5;
pub const ra8_test_file_collision: Ra8TestFileStatus = 6;
pub const ra8_test_file_error: Ra8TestFileStatus = 7;

pub const Ra8TestFileResult = extern struct {
    status: Ra8TestFileStatus = ra8_test_file_ok,
    required: usize = 0,
    supplied: usize = 0,
    transferred: usize = 0,
    os_error: c_int = 0,
    cleanup_error: c_int = 0,
    published: bool = false,
};

pub const Ra8TestFileOps = extern struct {
    context: ?*anyopaque = null,
    open_path: ?*const fn (?*anyopaque, ?[*:0]const u8, c_int, Mode) c_int = null,
    open_at: ?*const fn (?*anyopaque, c_int, ?[*:0]const u8, c_int, Mode) c_int = null,
    stat_fd: ?*const fn (?*anyopaque, c_int, ?*PosixStat) c_int = null,
    stat_at: ?*const fn (?*anyopaque, c_int, ?[*:0]const u8, ?*PosixStat, c_int) c_int = null,
    read_at: ?*const fn (?*anyopaque, c_int, ?*anyopaque, usize, Off) isize = null,
    write_at: ?*const fn (?*anyopaque, c_int, ?*const anyopaque, usize, Off) isize = null,
    sync_fd: ?*const fn (?*anyopaque, c_int) c_int = null,
    rename_at: ?*const fn (?*anyopaque, c_int, ?[*:0]const u8, c_int, ?[*:0]const u8) c_int = null,
    unlink_at: ?*const fn (?*anyopaque, c_int, ?[*:0]const u8, c_int) c_int = null,
    close_fd: ?*const fn (?*anyopaque, c_int) c_int = null,
};

fn tfPathLength(path: ?[*:0]const u8, length: *usize) bool {
    if (path == null) return false;
    var count: usize = 0;
    while (count < ra8_test_file_path_cap and path.?[count] != 0) : (count += 1) {}
    if (count == 0 or count == ra8_test_file_path_cap) return false;
    length.* = count;
    return true;
}

fn tfOpsValid(ops_opt: ?*const Ra8TestFileOps) bool {
    const ops = ops_opt orelse return false;
    return ops.open_path != null and ops.open_at != null and ops.stat_fd != null and
        ops.stat_at != null and ops.read_at != null and ops.write_at != null and
        ops.sync_fd != null and ops.rename_at != null and ops.unlink_at != null and
        ops.close_fd != null;
}

fn tfFail(result: *Ra8TestFileResult, status: Ra8TestFileStatus, os_error: c_int) void {
    if (result.status == ra8_test_file_ok) {
        result.status = status;
        result.os_error = os_error;
    }
}

fn tfOpen(ops: *const Ra8TestFileOps, path: ?[*:0]const u8, flags: c_int, mode: Mode) c_int {
    var retries: usize = 0;
    while (true) {
        const r = ops.open_path.?(ops.context, path, flags, mode);
        if (!(r < 0 and __errno_location().* == EINTR)) return r;
        retries += 1;
        if (retries > ra8_test_file_retry_limit) return r;
    }
}

fn tfOpenAt(ops: *const Ra8TestFileOps, dir_fd: c_int, path: ?[*:0]const u8, flags: c_int, mode: Mode) c_int {
    var retries: usize = 0;
    while (true) {
        const r = ops.open_at.?(ops.context, dir_fd, path, flags, mode);
        if (!(r < 0 and __errno_location().* == EINTR)) return r;
        retries += 1;
        if (retries > ra8_test_file_retry_limit) return r;
    }
}

fn tfStat(ops: *const Ra8TestFileOps, descriptor: c_int, status: *PosixStat) c_int {
    var retries: usize = 0;
    while (true) {
        const r = ops.stat_fd.?(ops.context, descriptor, status);
        if (!(r < 0 and __errno_location().* == EINTR)) return r;
        retries += 1;
        if (retries > ra8_test_file_retry_limit) return r;
    }
}

fn tfStatAt(ops: *const Ra8TestFileOps, dir_fd: c_int, path: ?[*:0]const u8, status: *PosixStat, flags: c_int) c_int {
    var retries: usize = 0;
    while (true) {
        const r = ops.stat_at.?(ops.context, dir_fd, path, status, flags);
        if (!(r < 0 and __errno_location().* == EINTR)) return r;
        retries += 1;
        if (retries > ra8_test_file_retry_limit) return r;
    }
}

fn tfPread(ops: *const Ra8TestFileOps, descriptor: c_int, destination: ?*anyopaque, length: usize, offset: Off) isize {
    var retries: usize = 0;
    while (true) {
        const r = ops.read_at.?(ops.context, descriptor, destination, length, offset);
        if (!(r < 0 and __errno_location().* == EINTR)) return r;
        retries += 1;
        if (retries > ra8_test_file_retry_limit) return r;
    }
}

fn tfPwrite(ops: *const Ra8TestFileOps, descriptor: c_int, source: ?*const anyopaque, length: usize, offset: Off) isize {
    var retries: usize = 0;
    while (true) {
        const r = ops.write_at.?(ops.context, descriptor, source, length, offset);
        if (!(r < 0 and __errno_location().* == EINTR)) return r;
        retries += 1;
        if (retries > ra8_test_file_retry_limit) return r;
    }
}

fn tfSync(ops: *const Ra8TestFileOps, descriptor: c_int) c_int {
    var retries: usize = 0;
    while (true) {
        const r = ops.sync_fd.?(ops.context, descriptor);
        if (!(r < 0 and __errno_location().* == EINTR)) return r;
        retries += 1;
        if (retries > ra8_test_file_retry_limit) return r;
    }
}

fn tfRename(ops: *const Ra8TestFileOps, old_dir_fd: c_int, old_path: ?[*:0]const u8, new_dir_fd: c_int, new_path: ?[*:0]const u8) c_int {
    var retries: usize = 0;
    while (true) {
        const r = ops.rename_at.?(ops.context, old_dir_fd, old_path, new_dir_fd, new_path);
        if (!(r < 0 and __errno_location().* == EINTR)) return r;
        retries += 1;
        if (retries > ra8_test_file_retry_limit) return r;
    }
}

fn tfUnlink(ops: *const Ra8TestFileOps, dir_fd: c_int, path: ?[*:0]const u8, flags: c_int) c_int {
    var retries: usize = 0;
    while (true) {
        const r = ops.unlink_at.?(ops.context, dir_fd, path, flags);
        if (!(r < 0 and __errno_location().* == EINTR)) return r;
        retries += 1;
        if (retries > ra8_test_file_retry_limit) return r;
    }
}

fn tfClose(ops: *const Ra8TestFileOps, descriptor: c_int, result: *Ra8TestFileResult) void {
    if (descriptor >= 0 and ops.close_fd.?(ops.context, descriptor) != 0) {
        if (result.status == ra8_test_file_ok) {
            result.status = ra8_test_file_error;
            result.os_error = __errno_location().*;
        } else if (result.cleanup_error == 0) {
            result.cleanup_error = __errno_location().*;
        }
    }
}

fn tfSameStat(before: *const PosixStat, after: *const PosixStat) bool {
    const same_times = before.mtim.sec == after.mtim.sec and
        before.mtim.nsec == after.mtim.nsec and
        before.ctim.sec == after.ctim.sec and
        before.ctim.nsec == after.ctim.nsec;
    return before.dev == after.dev and before.ino == after.ino and
        before.mode == after.mode and before.size == after.size and same_times;
}

fn tfIsReg(mode: Mode) bool {
    return (mode & S_IFMT) == S_IFREG;
}

fn tfSpansValid(destination: ?[*]const u8, staging: ?[*]const u8, length: usize) bool {
    if (length == 0) return true;
    if (destination == null or staging == null) return false;
    const dst = @intFromPtr(destination);
    const tmp = @intFromPtr(staging);
    if (length > (std.math.maxInt(usize) - dst) or length > (std.math.maxInt(usize) - tmp)) {
        return false;
    }
    return (dst + length) <= tmp or (tmp + length) <= dst;
}

pub fn internal_ra8_test_file_temp_name(leaf: ?[*:0]const u8, attempt: usize, temporary: ?[*]u8) bool {
    if (leaf == null or temporary == null) return false;
    const suffix = ".ra8tmp.";
    const hex = "0123456789abcdef";
    const leaf_len = std.mem.len(@as([*:0]const u8, @ptrCast(leaf)));
    const total = 1 + leaf_len + suffix.len + 1;
    if (attempt >= ra8_test_file_temp_attempts or total >= ra8_test_file_temp_cap) {
        return false;
    }
    temporary.?[0] = '.';
    @memcpy(temporary.?[1 .. 1 + leaf_len], leaf.?[0..leaf_len]);
    @memcpy(temporary.?[1 + leaf_len .. 1 + leaf_len + suffix.len], suffix);
    temporary.?[1 + leaf_len + suffix.len] = hex[attempt & 0x0F];
    temporary.?[total] = 0;
    return true;
}

fn tfSplit(path: ?[*:0]const u8, parent: [*]u8, leaf: [*]u8) bool {
    var length: usize = 0;
    if (!tfPathLength(path, &length) or path.?[length - 1] == '/') return false;
    var slash = length;
    while (slash > 0 and path.?[slash - 1] != '/') : (slash -= 1) {}
    const leaf_length = length - slash;
    if (leaf_length == 0 or leaf_length >= ra8_test_file_leaf_cap) return false;
    @memcpy(leaf[0..leaf_length], path.?[slash .. slash + leaf_length]);
    leaf[leaf_length] = 0;
    if (std.mem.eql(u8, leaf[0..leaf_length], ".") or std.mem.eql(u8, leaf[0..leaf_length], "..")) {
        return false;
    }
    const parent_length: usize = if (slash <= 1) 1 else slash - 1;
    if (slash == 0) {
        parent[0] = '.';
    } else {
        @memcpy(parent[0..parent_length], path.?[0..parent_length]);
    }
    parent[parent_length] = 0;
    return true;
}

pub fn internal_test_file_read_with_ops(
    ops_opt: ?*const Ra8TestFileOps,
    path: ?[*:0]const u8,
    destination: ?[*]u8,
    destination_capacity: usize,
    staging: ?[*]u8,
    staging_capacity: usize,
) Ra8TestFileResult {
    var result: Ra8TestFileResult = .{
        .status = ra8_test_file_invalid,
        .supplied = @min(destination_capacity, staging_capacity),
    };
    var path_length: usize = 0;
    if (!tfOpsValid(ops_opt) or !tfPathLength(path, &path_length)) return result;
    const ops = ops_opt.?;
    result.status = ra8_test_file_ok;

    const descriptor = tfOpen(ops, path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK, 0);
    if (descriptor < 0) {
        tfFail(&result, ra8_test_file_error, __errno_location().*);
        return result;
    }

    var before: PosixStat = PosixStat{};
    if (tfStat(ops, descriptor, &before) != 0) {
        tfFail(&result, ra8_test_file_error, __errno_location().*);
    } else if (!tfIsReg(before.mode)) {
        tfFail(&result, ra8_test_file_nonregular, 0);
    } else if (before.size < 0) {
        tfFail(&result, ra8_test_file_invalid, 0);
    } else {
        result.required = @intCast(before.size);
    }

    if (result.status == ra8_test_file_ok and result.required > result.supplied) {
        tfFail(&result, ra8_test_file_capacity, 0);
    }
    if (result.status == ra8_test_file_ok and !tfSpansValid(destination, staging, result.required)) {
        tfFail(&result, ra8_test_file_invalid, 0);
    }
    if (result.status == ra8_test_file_ok) {
        var offset: usize = 0;
        while (offset < result.required and result.status == ra8_test_file_ok) {
            const remaining = result.required - offset;
            const got = tfPread(ops, descriptor, staging.? + offset, remaining, @intCast(offset));
            if (got < 0) {
                tfFail(&result, ra8_test_file_error, __errno_location().*);
            } else if (got == 0) {
                tfFail(&result, ra8_test_file_short, 0);
            } else if (@as(usize, @intCast(got)) > remaining) {
                tfFail(&result, ra8_test_file_invalid, 0);
            } else {
                offset += @intCast(got);
            }
        }
    }
    if (result.status == ra8_test_file_ok) {
        var extra: u8 = 0;
        const got = tfPread(ops, descriptor, &extra, 1, @intCast(result.required));
        if (got < 0) {
            tfFail(&result, ra8_test_file_error, __errno_location().*);
        } else if (got != 0) {
            tfFail(&result, ra8_test_file_changed, 0);
        }
    }
    if (result.status == ra8_test_file_ok or result.status == ra8_test_file_capacity) {
        var after: PosixStat = PosixStat{};
        if (tfStat(ops, descriptor, &after) != 0) {
            result.status = ra8_test_file_error;
            result.os_error = __errno_location().*;
        } else if (!tfSameStat(&before, &after)) {
            result.status = ra8_test_file_changed;
            result.os_error = 0;
        }
    }

    tfClose(ops, descriptor, &result);
    if (result.status == ra8_test_file_ok and result.required != 0 and destination == null) {
        tfFail(&result, ra8_test_file_invalid, 0);
    }
    if (result.status == ra8_test_file_ok) {
        if (result.required != 0) {
            @memcpy(destination.?[0..result.required], staging.?[0..result.required]);
        }
        result.transferred = result.required;
    }
    return result;
}

pub fn internal_test_file_replace_with_ops(
    ops_opt: ?*const Ra8TestFileOps,
    path: ?[*:0]const u8,
    source: ?[*]const u8,
    length: usize,
) Ra8TestFileResult {
    var result: Ra8TestFileResult = .{
        .status = ra8_test_file_invalid,
        .required = length,
        .supplied = length,
    };
    var parent: [ra8_test_file_path_cap:0]u8 = @splat(0);
    var leaf: [ra8_test_file_leaf_cap:0]u8 = @splat(0);
    if (!tfOpsValid(ops_opt) or (source == null and length != 0) or
        length > @as(usize, @intCast(std.math.maxInt(i64))) or
        !tfSplit(path, &parent, &leaf))
    {
        return result;
    }
    const ops = ops_opt.?;
    result.status = ra8_test_file_ok;

    const parent_fd = tfOpen(ops, &parent, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW, 0);
    if (parent_fd < 0) {
        tfFail(&result, ra8_test_file_error, __errno_location().*);
        return result;
    }

    var dest: PosixStat = PosixStat{};
    if (tfStatAt(ops, parent_fd, &leaf, &dest, AT_SYMLINK_NOFOLLOW) == 0) {
        if (!tfIsReg(dest.mode)) {
            tfFail(&result, ra8_test_file_nonregular, 0);
        }
    } else if (__errno_location().* != ENOENT) {
        tfFail(&result, ra8_test_file_error, __errno_location().*);
    }

    var temporary: [ra8_test_file_temp_cap:0]u8 = @splat(0);
    var staged_fd: c_int = -1;
    if (result.status == ra8_test_file_ok) {
        var attempt: usize = 0;
        while (attempt < ra8_test_file_temp_attempts) : (attempt += 1) {
            if (!internal_ra8_test_file_temp_name(&leaf, attempt, &temporary)) break;
            const fd = tfOpenAt(
                ops,
                parent_fd,
                &temporary,
                O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK,
                0o600,
            );
            if (fd >= 0) {
                staged_fd = fd;
                break;
            }
            if (__errno_location().* != EEXIST) {
                tfFail(&result, ra8_test_file_error, __errno_location().*);
                break;
            }
        }
        if (staged_fd < 0 and result.status == ra8_test_file_ok) {
            tfFail(&result, ra8_test_file_collision, EEXIST);
        }
    }

    if (staged_fd >= 0) {
        var offset: usize = 0;
        while (offset < length and result.status == ra8_test_file_ok) {
            const remaining = length - offset;
            const wrote = tfPwrite(ops, staged_fd, source.? + offset, remaining, @intCast(offset));
            if (wrote < 0) {
                tfFail(&result, ra8_test_file_error, __errno_location().*);
            } else if (wrote == 0) {
                tfFail(&result, ra8_test_file_short, 0);
            } else if (@as(usize, @intCast(wrote)) > remaining) {
                tfFail(&result, ra8_test_file_invalid, 0);
            } else {
                offset += @intCast(wrote);
            }
        }
        var staged: PosixStat = .{};
        if (result.status == ra8_test_file_ok and tfStat(ops, staged_fd, &staged) != 0) {
            tfFail(&result, ra8_test_file_error, __errno_location().*);
        } else if (result.status == ra8_test_file_ok and
            (!tfIsReg(staged.mode) or staged.size < 0 or @as(usize, @intCast(staged.size)) != length))
        {
            tfFail(&result, ra8_test_file_short, 0);
        }
        if (result.status == ra8_test_file_ok and tfSync(ops, staged_fd) != 0) {
            tfFail(&result, ra8_test_file_error, __errno_location().*);
        }
        tfClose(ops, staged_fd, &result);
    }

    if (result.status == ra8_test_file_ok) {
        if (tfRename(ops, parent_fd, &temporary, parent_fd, &leaf) != 0) {
            tfFail(&result, ra8_test_file_error, __errno_location().*);
        } else {
            result.published = true;
            result.transferred = length;
        }
    }

    if (!result.published and staged_fd >= 0) {
        if (temporary[0] != 0 and tfUnlink(ops, parent_fd, &temporary, 0) != 0 and result.cleanup_error == 0) {
            result.cleanup_error = __errno_location().*;
        }
    } else if (tfSync(ops, parent_fd) != 0) {
        tfFail(&result, ra8_test_file_error, __errno_location().*);
    }

    tfClose(ops, parent_fd, &result);
    return result;
}

fn tfPosixOpen(_: ?*anyopaque, path: ?[*:0]const u8, flags: c_int, mode: Mode) c_int {
    return open(path, flags, mode);
}
fn tfPosixOpenAt(_: ?*anyopaque, dir_fd: c_int, path: ?[*:0]const u8, flags: c_int, mode: Mode) c_int {
    return openat(dir_fd, path, flags, mode);
}
fn tfPosixStat(_: ?*anyopaque, descriptor: c_int, status: ?*PosixStat) c_int {
    return fstat(descriptor, @ptrCast(status));
}
fn tfPosixStatAt(_: ?*anyopaque, dir_fd: c_int, path: ?[*:0]const u8, status: ?*PosixStat, flags: c_int) c_int {
    return fstatat(dir_fd, path, @ptrCast(status), flags);
}
fn tfPosixPread(_: ?*anyopaque, descriptor: c_int, destination: ?*anyopaque, length: usize, offset: Off) isize {
    return pread(descriptor, destination, length, offset);
}
fn tfPosixPwrite(_: ?*anyopaque, descriptor: c_int, source: ?*const anyopaque, length: usize, offset: Off) isize {
    return pwrite(descriptor, source, length, offset);
}
fn tfPosixSync(_: ?*anyopaque, descriptor: c_int) c_int {
    return fsync(descriptor);
}
fn tfPosixRename(_: ?*anyopaque, old_dir_fd: c_int, old_path: ?[*:0]const u8, new_dir_fd: c_int, new_path: ?[*:0]const u8) c_int {
    return renameat(old_dir_fd, old_path, new_dir_fd, new_path);
}
fn tfPosixUnlink(_: ?*anyopaque, dir_fd: c_int, path: ?[*:0]const u8, flags: c_int) c_int {
    return unlinkat(dir_fd, path, flags);
}
fn tfPosixClose(_: ?*anyopaque, descriptor: c_int) c_int {
    return close(descriptor);
}

fn tfPosixOps() Ra8TestFileOps {
    return .{
        .context = null,
        .open_path = &tfPosixOpen,
        .open_at = &tfPosixOpenAt,
        .stat_fd = &tfPosixStat,
        .stat_at = &tfPosixStatAt,
        .read_at = &tfPosixPread,
        .write_at = &tfPosixPwrite,
        .sync_fd = &tfPosixSync,
        .rename_at = &tfPosixRename,
        .unlink_at = &tfPosixUnlink,
        .close_fd = &tfPosixClose,
    };
}

pub fn internal_test_file_read(
    path: ?[*:0]const u8,
    destination: ?[*]u8,
    destination_capacity: usize,
    staging: ?[*]u8,
    staging_capacity: usize,
) Ra8TestFileResult {
    const ops = tfPosixOps();
    return internal_test_file_read_with_ops(&ops, path, destination, destination_capacity, staging, staging_capacity);
}

pub fn internal_test_file_replace(
    path: ?[*:0]const u8,
    source: ?[*]const u8,
    length: usize,
) Ra8TestFileResult {
    const ops = tfPosixOps();
    return internal_test_file_replace_with_ops(&ops, path, source, length);
}
