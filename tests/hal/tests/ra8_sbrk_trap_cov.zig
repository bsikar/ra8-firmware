//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Line-coverage + death test for the newlib `_sbrk()` trap.

const builtin = @import("builtin");
const std = @import("std");
const c = @import("hal_part2_api");
const fw_core = @import("fw_core");

const TrapMode = enum(u8) {
    pipe_and_exit = 0,
    die = 1,
};

const k_sbrk_incr: isize = 32;
const k_child_returned: i32 = 43;
const k_death_watchdog_s: isize = 10;

var s_trap_mode: TrapMode = .die;
var s_pipe_wr: std.posix.fd_t = -1;
var s_watchdog_fired: std.atomic.Value(u32) = .init(0);

fn setRealAlarm(secs: isize) void {
    const tv: std.os.linux.itimerspec = .{
        .it_interval = .{ .sec = 0, .nsec = 0 },
        .it_value = .{ .sec = secs, .nsec = 0 },
    };
    _ = std.os.linux.setitimer(@backingInt(std.os.linux.ITIMER.REAL), &tv, null);
}

fn writeAll(fd: std.posix.fd_t, bytes: []const u8) void {
    var off: usize = 0;
    while (off < bytes.len) {
        const rc = std.os.linux.write(fd, bytes[off..].ptr, bytes.len - off);
        if (std.os.linux.errno(rc) != .SUCCESS or rc == 0) break;
        off += rc;
    }
}

fn readExact(fd: std.posix.fd_t, buf: []u8) !void {
    var off: usize = 0;
    while (off < buf.len) {
        const rc = std.os.linux.read(fd, buf[off..].ptr, buf.len - off);
        if (std.os.linux.errno(rc) != .SUCCESS or rc == 0) return error.UnexpectedEof;
        off += rc;
    }
}

/// Strong override of the weak `ra8_fatal_error` sink.
export fn ra8_fatal_error(tag: ?[*:0]const u8, message: ?[*:0]const u8, err: u32) callconv(.c) noreturn {
    if (s_trap_mode == .pipe_and_exit and s_pipe_wr >= 0) {
        const tag_slice: []const u8 = if (tag) |t| std.mem.sliceTo(t, 0) else "";
        const msg_slice: []const u8 = if (message) |m| std.mem.sliceTo(m, 0) else "";
        const header: [3]u32 = .{
            err,
            @intCast(tag_slice.len),
            @intCast(msg_slice.len),
        };
        writeAll(s_pipe_wr, std.mem.asBytes(&header));
        writeAll(s_pipe_wr, tag_slice);
        writeAll(s_pipe_wr, msg_slice);
        _ = std.os.linux.close(s_pipe_wr);
        std.os.linux.exit_group(0);
    }
    std.posix.raise(std.posix.SIG.ABRT) catch {};
    std.os.linux.exit_group(134);
}

fn deathWatchdog(sig: std.posix.SIG) callconv(.c) void {
    _ = sig;
    s_watchdog_fired.store(1, .release);
}

test "sbrk trap: enters the fatal sink with the heap-free policy tag" {
    var fds: [2]std.posix.fd_t = undefined;
    try std.testing.expectEqual(std.os.linux.E.SUCCESS, std.os.linux.errno(std.os.linux.pipe(&fds)));

    const fork_rc = std.os.linux.fork();
    try std.testing.expectEqual(std.os.linux.E.SUCCESS, std.os.linux.errno(fork_rc));
    const pid: std.os.linux.pid_t = @intCast(fork_rc);

    if (pid == 0) {
        _ = std.os.linux.close(fds[0]);
        s_pipe_wr = fds[1];
        s_trap_mode = .pipe_and_exit;
        _ = fw_core.sbrk.trap(k_sbrk_incr);
        std.os.linux.exit_group(k_child_returned);
    }

    _ = std.os.linux.close(fds[1]);
    defer _ = std.os.linux.close(fds[0]);

    var header: [3]u32 = undefined;
    try readExact(fds[0], std.mem.asBytes(&header));
    const err_val = header[0];
    const tag_len: usize = header[1];
    const msg_len: usize = header[2];

    var tag_buf: [64]u8 = undefined;
    var msg_buf: [256]u8 = undefined;
    try std.testing.expect(tag_len <= tag_buf.len);
    try std.testing.expect(msg_len <= msg_buf.len);
    try readExact(fds[0], tag_buf[0..tag_len]);
    try readExact(fds[0], msg_buf[0..msg_len]);

    var status: i32 = 0;
    const wait_rc = std.os.linux.waitpid(pid, &status, 0);
    try std.testing.expectEqual(std.os.linux.E.SUCCESS, std.os.linux.errno(wait_rc));
    try std.testing.expectEqual(pid, @as(std.os.linux.pid_t, @intCast(wait_rc)));
    const ustatus: u32 = @bitCast(status);
    try std.testing.expect(std.posix.W.IFEXITED(ustatus));
    try std.testing.expectEqual(@as(u8, 0), std.posix.W.EXITSTATUS(ustatus));

    try std.testing.expectEqualStrings("SBRK", tag_buf[0..tag_len]);
    try std.testing.expect(std.mem.indexOf(u8, msg_buf[0..msg_len], "heap-free") != null);
    try std.testing.expectEqual(@as(u32, 0), err_val);
}

test "sbrk trap: forked child halts and never returns from _sbrk" {
    s_watchdog_fired.store(0, .release);

    const fork_rc = std.os.linux.fork();
    try std.testing.expectEqual(std.os.linux.E.SUCCESS, std.os.linux.errno(fork_rc));
    const pid: std.os.linux.pid_t = @intCast(fork_rc);

    if (pid == 0) {
        const no_core: std.posix.rlimit = .{ .cur = 0, .max = 0 };
        std.posix.setrlimit(.CORE, no_core) catch {};
        if (builtin.os.tag == .linux) {
            _ = std.posix.prctl(.SET_DUMPABLE, .{0}) catch {};
        }
        s_trap_mode = .die;
        _ = fw_core.sbrk.trap(k_sbrk_incr);
        std.os.linux.exit_group(k_child_returned);
    }

    const sa: std.posix.Sigaction = .{
        .handler = .{ .handler = deathWatchdog },
        .mask = std.posix.sigemptyset(),
        .flags = 0,
    };
    std.posix.sigaction(std.posix.SIG.ALRM, &sa, null);
    setRealAlarm(k_death_watchdog_s);

    var status: i32 = 0;
    const wait_rc = std.os.linux.waitpid(pid, &status, 0);
    setRealAlarm(0);

    if (std.os.linux.errno(wait_rc) != .SUCCESS and s_watchdog_fired.load(.acquire) != 0) {
        std.posix.kill(pid, std.posix.SIG.KILL) catch {};
        _ = std.os.linux.waitpid(pid, &status, 0);
        return error.WatchdogExpired;
    }

    try std.testing.expectEqual(std.os.linux.E.SUCCESS, std.os.linux.errno(wait_rc));
    try std.testing.expectEqual(pid, @as(std.os.linux.pid_t, @intCast(wait_rc)));
    const ustatus: u32 = @bitCast(status);
    try std.testing.expect(std.posix.W.IFSIGNALED(ustatus));
    try std.testing.expectEqual(std.posix.SIG.ABRT, std.posix.W.TERMSIG(ustatus));
}
