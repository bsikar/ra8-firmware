//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig POSIX test file, output, and minimal unity helpers for `tests/core/tests/*`
//! (zero `extern fn`, zero `callconv(.c)`).

const std = @import("std");

pub const Mode = std.c.mode_t;
pub const Off = std.c.off_t;
pub const Pid = std.c.pid_t;
pub const Timespec = extern struct {
    sec: i64 = 0,
    nsec: i64 = 0,
};

pub const PosixStat = extern struct {
    dev: u64 = 0,
    ino: u64 = 0,
    mode: Mode = 0,
    size: Off = 0,
    mtim: Timespec = .{},
    ctim: Timespec = .{},
};

pub const STDERR_FILENO: c_int = 2;
pub const F_OK: c_int = 0;

pub const EPERM: c_int = @backingInt(std.c.E.PERM);
pub const ENOENT: c_int = @backingInt(std.c.E.NOENT);
pub const EINTR: c_int = @backingInt(std.c.E.INTR);
pub const EIO: c_int = @backingInt(std.c.E.IO);
pub const EBADF: c_int = @backingInt(std.c.E.BADF);
pub const EAGAIN: c_int = @backingInt(std.c.E.AGAIN);
pub const EACCES: c_int = @backingInt(std.c.E.ACCES);
pub const EEXIST: c_int = @backingInt(std.c.E.EXIST);
pub const EINVAL: c_int = @backingInt(std.c.E.INVAL);
pub const EFBIG: c_int = @backingInt(std.c.E.FBIG);
pub const ENOSPC: c_int = @backingInt(std.c.E.NOSPC);
pub const EPIPE: c_int = @backingInt(std.c.E.PIPE);
pub const EOVERFLOW: c_int = @backingInt(std.c.E.OVERFLOW);
pub const EDQUOT: c_int = @backingInt(std.c.E.DQUOT);

pub const O_RDONLY: c_int = 0;
pub const O_WRONLY: c_int = 1;
pub const O_CREAT: c_int = 0x40;
pub const O_EXCL: c_int = 0x80;
pub const O_NONBLOCK: c_int = 0x800;
pub const O_DIRECTORY: c_int = 0x10000;
pub const O_NOFOLLOW: c_int = 0x20000;
pub const O_CLOEXEC: c_int = 0x80000;
pub const AT_SYMLINK_NOFOLLOW: c_int = 0x100;

pub const S_IFMT: Mode = 0o170000;
pub const S_IFREG: Mode = 0o100000;
pub const S_IFIFO: Mode = 0o010000;

pub inline fn __errno_location() *c_int {
    return std.c._errno();
}

pub fn WIFEXITED(status: c_int) bool {
    return (status & 0x7F) == 0;
}

pub fn WEXITSTATUS(status: c_int) c_int {
    return (status >> 8) & 0xFF;
}

pub fn open(path: ?[*:0]const u8, flags: c_int, mode: Mode) c_int {
    const p = path orelse return -1;
    const o_flags: std.c.O = @bitCast(@as(u32, @bitCast(flags)));
    return std.c.open(p, o_flags, mode);
}

pub fn openat(dirfd: c_int, path: ?[*:0]const u8, flags: c_int, mode: Mode) c_int {
    const p = path orelse return -1;
    const o_flags: std.c.O = @bitCast(@as(u32, @bitCast(flags)));
    return std.c.openat(dirfd, p, o_flags, mode);
}

fn linuxResult(rc: usize) c_int {
    const signed: isize = @bitCast(rc);
    if (signed < 0) {
        __errno_location().* = @intCast(-signed);
        return -1;
    }
    return @intCast(signed);
}

fn fillStatFromStatx(buf: *PosixStat, sx: *const std.os.linux.Statx) void {
    buf.* = .{
        .dev = (@as(u64, sx.dev_major) << 32) | @as(u64, sx.dev_minor),
        .ino = sx.ino,
        .mode = sx.mode,
        .size = @intCast(sx.size),
        .mtim = .{ .sec = sx.mtime.sec, .nsec = sx.mtime.nsec },
        .ctim = .{ .sec = sx.ctime.sec, .nsec = sx.ctime.nsec },
    };
}

pub fn fstat(fd: c_int, buf: *PosixStat) c_int {
    var sx: std.os.linux.Statx = undefined;
    const rc = linuxResult(std.os.linux.statx(fd, "", std.os.linux.AT.EMPTY_PATH, std.os.linux.STATX.BASIC_STATS, &sx));
    if (rc == 0) fillStatFromStatx(buf, &sx);
    return rc;
}

pub fn fstatat(dirfd: c_int, path: ?[*:0]const u8, buf: *PosixStat, flags: c_int) c_int {
    const p = path orelse {
        __errno_location().* = EINVAL;
        return -1;
    };
    var sx: std.os.linux.Statx = undefined;
    const rc = linuxResult(std.os.linux.statx(dirfd, p, @intCast(flags), std.os.linux.STATX.BASIC_STATS, &sx));
    if (rc == 0) fillStatFromStatx(buf, &sx);
    return rc;
}

pub fn pread(fd: c_int, buf: ?*anyopaque, count: usize, offset: Off) isize {
    const dst: [*]u8 = @ptrCast(buf orelse return -1);
    return std.c.pread(fd, dst, count, offset);
}

pub fn pwrite(fd: c_int, buf: ?*const anyopaque, count: usize, offset: Off) isize {
    const src: [*]const u8 = @ptrCast(buf orelse return -1);
    return std.c.pwrite(fd, src, count, offset);
}

pub fn fsync(fd: c_int) c_int {
    return std.c.fsync(fd);
}

pub fn renameat(olddirfd: c_int, oldpath: ?[*:0]const u8, newdirfd: c_int, newpath: ?[*:0]const u8) c_int {
    return std.c.renameat(olddirfd, oldpath orelse return -1, newdirfd, newpath orelse return -1);
}

pub fn unlinkat(dirfd: c_int, path: ?[*:0]const u8, flags: c_int) c_int {
    return std.c.unlinkat(dirfd, path orelse return -1, @intCast(flags));
}

pub fn close(fd: c_int) c_int {
    return std.c.close(fd);
}

pub fn pipe(fds: *[2]c_int) c_int {
    return std.c.pipe(fds);
}

pub fn read(fd: c_int, buf: ?*anyopaque, count: usize) isize {
    const dst: [*]u8 = @ptrCast(buf orelse return -1);
    return std.c.read(fd, dst, count);
}

pub fn write(fd: c_int, buf: ?*const anyopaque, count: usize) isize {
    const src: [*]const u8 = @ptrCast(buf orelse return -1);
    return std.c.write(fd, src, count);
}

pub fn access(path: ?[*:0]const u8, mode: c_int) c_int {
    return std.c.access(path orelse return -1, @intCast(mode));
}

pub fn mkdir(path: ?[*:0]const u8, mode: Mode) c_int {
    return std.c.mkdir(path orelse return -1, mode);
}

pub fn rmdir(path: ?[*:0]const u8) c_int {
    return std.c.rmdir(path orelse return -1);
}

pub fn symlink(target: ?[*:0]const u8, linkpath: ?[*:0]const u8) c_int {
    return std.c.symlink(target orelse return -1, linkpath orelse return -1);
}

pub fn unlink(path: ?[*:0]const u8) c_int {
    return std.c.unlink(path orelse return -1);
}

pub fn fork() Pid {
    return std.c.fork();
}

pub fn dup2(oldfd: c_int, newfd: c_int) c_int {
    return std.c.dup2(oldfd, newfd);
}

pub fn waitpid(pid: Pid, status: ?*c_int, options: c_int) Pid {
    return std.c.waitpid(pid, status, options);
}

pub fn _exit(status: c_int) noreturn {
    std.c._exit(status);
}

pub fn exit(status: c_int) noreturn {
    std.c.exit(status);
}

pub fn mkfifo(path: ?[*:0]const u8, mode: Mode) c_int {
    const p = path orelse {
        __errno_location().* = EINVAL;
        return -1;
    };
    const rc = std.os.linux.mknod(p, S_IFIFO | mode, 0);
    const signed: isize = @bitCast(rc);
    if (signed < 0) {
        __errno_location().* = @intCast(-signed);
        return -1;
    }
    return 0;
}

var mkdtemp_counter: u32 = 0;

pub fn mkdtemp(template: ?[*:0]u8) ?[*:0]u8 {
    const tmpl = template orelse {
        __errno_location().* = EINVAL;
        return null;
    };
    const slice = std.mem.sliceTo(tmpl, 0);
    if (slice.len < 6 or !std.mem.eql(u8, slice[slice.len - 6 ..], "XXXXXX")) {
        __errno_location().* = EINVAL;
        return null;
    }
    const base_len = slice.len - 6;
    const pid: u32 = @bitCast(std.c.getpid());
    const alpha = "0123456789abcdefghijklmnopqrstuvwxyz";
    var attempt: u32 = 0;
    while (attempt < 1024) : (attempt += 1) {
        mkdtemp_counter +%= 1;
        var val: u64 = (@as(u64, pid) << 20) ^ @as(u64, mkdtemp_counter) ^ (@as(u64, attempt) * 2654435761);
        for (0..6) |i| {
            tmpl[base_len + i] = alpha[@intCast(val % alpha.len)];
            val /= alpha.len;
        }
        if (mkdir(tmpl, 0o700) == 0) return tmpl;
        if (__errno_location().* != EEXIST) return null;
    }
    __errno_location().* = EEXIST;
    return null;
}

pub fn ignoreSigpipe(prev: *std.c.Sigaction) void {
    var act: std.c.Sigaction = .{
        .handler = .{ .handler = std.c.SIG.IGN },
        .mask = undefined,
        .flags = 0,
    };
    _ = std.c.sigemptyset(&act.mask);
    _ = std.c.sigaction(std.c.SIG.PIPE, &act, prev);
}

pub fn restoreSigpipe(prev: *const std.c.Sigaction) void {
    _ = std.c.sigaction(std.c.SIG.PIPE, prev, null);
}

// ---- Pure-Zig test output helpers ------------------------------------
pub const ra8_test_output_text_cap: usize = 65535;
pub const ra8_test_output_dec_cap: usize = 20;
pub const ra8_test_output_hex_cap: usize = 16;
pub const ra8_test_output_dec_base: usize = 10;
pub const ra8_test_output_hex_base: usize = 16;
pub const ra8_test_output_fixed_scale: usize = 100;

pub const Ra8TestOutputStatus = u8;
pub const ra8_test_output_ok: Ra8TestOutputStatus = 0;
pub const ra8_test_output_invalid: Ra8TestOutputStatus = 1;
pub const ra8_test_output_short: Ra8TestOutputStatus = 2;
pub const ra8_test_output_error: Ra8TestOutputStatus = 3;

pub const Ra8TestOutputResult = extern struct {
    status: Ra8TestOutputStatus = ra8_test_output_ok,
    accepted: usize = 0,
    os_error: c_int = 0,
};

pub const Ra8TestOutputWriteFn = ?*const fn (?*anyopaque, ?[*]const u8, usize) Ra8TestOutputResult;

pub const Ra8TestOutput = extern struct {
    write: Ra8TestOutputWriteFn = null,
    context: ?*anyopaque = null,
    status: Ra8TestOutputStatus = ra8_test_output_ok,
    os_error: c_int = 0,
};

pub const Ra8TestOutputFd = extern struct {
    descriptor: c_int = 0,
};

pub fn internal_test_output_init(
    output: ?*Ra8TestOutput,
    write_fn: Ra8TestOutputWriteFn,
    context: ?*anyopaque,
) bool {
    const out = output orelse return false;
    if (write_fn == null or context == null) return false;
    out.write = write_fn;
    out.context = context;
    out.status = ra8_test_output_ok;
    out.os_error = 0;
    return true;
}

fn internalTestOutputFdWrite(
    context: ?*anyopaque,
    bytes: ?[*]const u8,
    length: usize,
) Ra8TestOutputResult {
    var result: Ra8TestOutputResult = .{};
    const ctx = context orelse {
        result.status = ra8_test_output_invalid;
        return result;
    };
    if (bytes == null and length != 0) {
        result.status = ra8_test_output_invalid;
        return result;
    }
    const state: *const Ra8TestOutputFd = @ptrCast(@alignCast(ctx));
    if (state.descriptor < 0) {
        result.status = ra8_test_output_invalid;
        return result;
    }
    if (length == 0) {
        result.status = ra8_test_output_ok;
        return result;
    }
    var accepted: isize = -1;
    while (true) {
        accepted = write(state.descriptor, bytes, length);
        if (!(accepted < 0 and __errno_location().* == EINTR)) break;
    }
    if (accepted < 0) {
        result.status = ra8_test_output_error;
        result.os_error = __errno_location().*;
        return result;
    }
    if (accepted == 0) {
        result.status = ra8_test_output_short;
        return result;
    }
    result.status = ra8_test_output_ok;
    result.accepted = @intCast(accepted);
    return result;
}

pub fn internal_test_output_fd_init(
    output: ?*Ra8TestOutput,
    state: ?*Ra8TestOutputFd,
    descriptor: c_int,
) bool {
    const st = state orelse return false;
    if (output == null or descriptor < 0) return false;
    st.descriptor = descriptor;
    return internal_test_output_init(output, &internalTestOutputFdWrite, st);
}

fn internalTestOutputLatch(
    output: ?*Ra8TestOutput,
    status: Ra8TestOutputStatus,
    os_error: c_int,
) Ra8TestOutputStatus {
    const out = output orelse return ra8_test_output_invalid;
    if (out.status == ra8_test_output_ok and status != ra8_test_output_ok) {
        out.status = status;
        out.os_error = os_error;
    }
    return out.status;
}

pub fn internal_test_output_write_all(
    output: ?*Ra8TestOutput,
    bytes: ?[*]const u8,
    length: usize,
) Ra8TestOutputStatus {
    const out = output orelse return ra8_test_output_invalid;
    const write_fn = out.write orelse return internalTestOutputLatch(out, ra8_test_output_invalid, 0);
    if (bytes == null and length != 0) {
        return internalTestOutputLatch(out, ra8_test_output_invalid, 0);
    }
    if (out.status != ra8_test_output_ok) return out.status;
    var offset: usize = 0;
    while (offset < length) {
        const remaining = length - offset;
        const result = write_fn(out.context, bytes.? + offset, remaining);
        if (result.accepted > remaining) {
            return internalTestOutputLatch(out, ra8_test_output_invalid, result.os_error);
        }
        if (result.status != ra8_test_output_ok) {
            return internalTestOutputLatch(out, result.status, result.os_error);
        }
        if (result.accepted == 0) {
            return internalTestOutputLatch(out, ra8_test_output_short, result.os_error);
        }
        offset += result.accepted;
    }
    return ra8_test_output_ok;
}

pub fn internal_test_output_text(output: ?*Ra8TestOutput, text: ?[*:0]const u8) Ra8TestOutputStatus {
    if (text == null) return internalTestOutputLatch(output, ra8_test_output_invalid, 0);
    var length: usize = 0;
    while (length < ra8_test_output_text_cap) : (length += 1) {
        if (text.?[length] == 0) {
            return internal_test_output_write_all(output, text, length);
        }
    }
    return internalTestOutputLatch(output, ra8_test_output_invalid, 0);
}

pub fn internal_test_output_u64(output: ?*Ra8TestOutput, value: u64) Ra8TestOutputStatus {
    var reversed: [ra8_test_output_dec_cap]u8 = undefined;
    var digits: usize = 0;
    var remaining = value;
    while (true) {
        reversed[digits] = @intCast('0' + (remaining % ra8_test_output_dec_base));
        remaining /= ra8_test_output_dec_base;
        digits += 1;
        if (remaining == 0) break;
    }
    var rendered: [ra8_test_output_dec_cap]u8 = undefined;
    for (0..digits) |i| {
        rendered[i] = reversed[digits - 1 - i];
    }
    return internal_test_output_write_all(output, &rendered, digits);
}

pub fn internal_test_output_i64(output: ?*Ra8TestOutput, value: i64) Ra8TestOutputStatus {
    var magnitude: u64 = @bitCast(value);
    if (value < 0) {
        const dash: [1]u8 = .{'-'};
        const st = internal_test_output_write_all(output, &dash, 1);
        if (st != ra8_test_output_ok) return st;
        magnitude = @as(u64, @intCast(-(value + 1))) + 1;
    }
    return internal_test_output_u64(output, magnitude);
}

pub fn internal_test_output_hex64(
    output: ?*Ra8TestOutput,
    value: u64,
    min_digits: u8,
    uppercase: bool,
) Ra8TestOutputStatus {
    if (min_digits == 0 or min_digits > ra8_test_output_hex_cap) {
        return internalTestOutputLatch(output, ra8_test_output_invalid, 0);
    }
    const digits_lut = if (uppercase) "0123456789ABCDEF" else "0123456789abcdef";
    var reversed: [ra8_test_output_hex_cap]u8 = undefined;
    var count: usize = 0;
    var remaining = value;
    while (true) {
        reversed[count] = digits_lut[@intCast(remaining % ra8_test_output_hex_base)];
        remaining /= ra8_test_output_hex_base;
        count += 1;
        if (remaining == 0) break;
    }
    while (count < min_digits) : (count += 1) {
        reversed[count] = '0';
    }
    var rendered: [ra8_test_output_hex_cap]u8 = undefined;
    for (0..count) |i| {
        rendered[i] = reversed[count - 1 - i];
    }
    return internal_test_output_write_all(output, &rendered, count);
}

pub fn internal_test_output_fixed2(output: ?*Ra8TestOutput, hundredths: u64) Ra8TestOutputStatus {
    var status = internal_test_output_u64(output, hundredths / ra8_test_output_fixed_scale);
    if (status == ra8_test_output_ok) {
        const dot: [1]u8 = .{'.'};
        status = internal_test_output_write_all(output, &dot, 1);
    }
    if (status == ra8_test_output_ok) {
        const fraction = [2]u8{
            @intCast('0' + ((hundredths / ra8_test_output_dec_base) % ra8_test_output_dec_base)),
            @intCast('0' + (hundredths % ra8_test_output_dec_base)),
        };
        status = internal_test_output_write_all(output, &fraction, fraction.len);
    }
    return status;
}

// ---- Pure-Zig unity_minimal helpers --------------------------------------
pub const unity_minimal_detail_cap: usize = 256;

pub fn internal_test_mark_truncated(detail: ?[*]u8, formatted_length: c_int) void {
    if (formatted_length < @as(c_int, @intCast(unity_minimal_detail_cap))) return;
    const marker = "...[truncated]";
    const offset = unity_minimal_detail_cap - (marker.len + 1);
    @memcpy(detail.?[offset .. offset + marker.len], marker);
    detail.?[offset + marker.len] = 0;
}

pub fn internal_test_fail(file: ?[*:0]const u8, line: c_int, detail: ?[*:0]const u8) void {
    var output: Ra8TestOutput = .{};
    var state: Ra8TestOutputFd = .{};
    if (internal_test_output_fd_init(&output, &state, STDERR_FILENO)) {
        _ = internal_test_output_text(&output, "[FAIL] ");
        _ = internal_test_output_text(&output, file);
        _ = internal_test_output_text(&output, ":");
        _ = internal_test_output_i64(&output, @intCast(line));
        _ = internal_test_output_text(&output, " ");
        _ = internal_test_output_text(&output, detail);
        _ = internal_test_output_text(&output, "\n");
    }
    exit(1);
}
