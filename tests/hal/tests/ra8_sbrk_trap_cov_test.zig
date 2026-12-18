//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Line-coverage + death test for the newlib `_sbrk()` trap.

const builtin = @import("builtin");
const std = @import("std");
const c = @import("hal_part2_compat");
const fw_core = @import("fw_core");

const TrapMode = enum(u8) {
    pipe_and_exit = 0,
    die = 1,
};

const k_sbrk_incr: isize = 32;
const k_child_returned: c_int = 43;
const k_death_watchdog_s: c_uint = 10;
const k_pr_set_dumpable: c_int = 4;

var s_trap_mode: TrapMode = .die;
var s_pipe_wr: std.posix.fd_t = -1;
var s_watchdog_fired: std.atomic.Value(u32) = .init(0);

fn writeAll(fd: std.posix.fd_t, bytes: []const u8) void {
    var off: usize = 0;
    while (off < bytes.len) {
        const n = std.c.write(fd, bytes[off..].ptr, bytes.len - off);
        if (n <= 0) break;
        off += @intCast(n);
    }
}

fn readExact(fd: std.posix.fd_t, buf: []u8) !void {
    var off: usize = 0;
    while (off < buf.len) {
        const n = std.c.read(fd, buf[off..].ptr, buf.len - off);
        if (n <= 0) return error.UnexpectedEof;
        off += @intCast(n);
    }
}

/// Strong override of the weak `ra8_fatal_error` sink.
export fn ra8_fatal_error(tag: [*c]const u8, message: [*c]const u8, err: u32) callconv(.c) noreturn {
    if (s_trap_mode == .pipe_and_exit and s_pipe_wr >= 0) {
        const tag_slice: []const u8 = if (tag != null) std.mem.span(tag) else "";
        const msg_slice: []const u8 = if (message != null) std.mem.span(message) else "";
        const header: [3]u32 = .{
            err,
            @intCast(tag_slice.len),
            @intCast(msg_slice.len),
        };
        writeAll(s_pipe_wr, std.mem.asBytes(&header));
        writeAll(s_pipe_wr, tag_slice);
        writeAll(s_pipe_wr, msg_slice);
        _ = std.c.close(s_pipe_wr);
        std.c._exit(0);
    }
    std.c.abort();
}

fn deathWatchdog(sig: std.posix.SIG) callconv(.c) void {
    _ = sig;
    s_watchdog_fired.store(1, .release);
}

test "sbrk trap: enters the fatal sink with the heap-free policy tag" {
    var fds: [2]std.posix.fd_t = undefined;
    try std.testing.expectEqual(@as(c_int, 0), std.c.pipe(&fds));

    const pid = std.c.fork();
    try std.testing.expect(pid >= 0);

    if (pid == 0) {
        _ = std.c.close(fds[0]);
        s_pipe_wr = fds[1];
        s_trap_mode = .pipe_and_exit;
        _ = fw_core.sbrk.trap(k_sbrk_incr);
        std.c._exit(k_child_returned);
    }

    _ = std.c.close(fds[1]);
    defer _ = std.c.close(fds[0]);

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

    var status: c_int = 0;
    const waited = std.c.waitpid(pid, &status, 0);
    try std.testing.expectEqual(pid, waited);
    const ustatus: u32 = @bitCast(status);
    try std.testing.expect(std.c.W.IFEXITED(ustatus));
    try std.testing.expectEqual(@as(u8, 0), std.c.W.EXITSTATUS(ustatus));

    try std.testing.expectEqualStrings("SBRK", tag_buf[0..tag_len]);
    try std.testing.expect(std.mem.indexOf(u8, msg_buf[0..msg_len], "heap-free") != null);
    try std.testing.expectEqual(@as(u32, 0), err_val);
}

test "sbrk trap: forked child halts and never returns from _sbrk" {
    s_watchdog_fired.store(0, .release);

    const pid = std.c.fork();
    try std.testing.expect(pid >= 0);

    if (pid == 0) {
        const no_core: std.c.rlimit = .{ .cur = 0, .max = 0 };
        std.posix.setrlimit(.CORE, no_core) catch {};
        if (builtin.os.tag == .linux) {
            _ = std.c.prctl(k_pr_set_dumpable, @as(c_ulong, 0));
        }
        s_trap_mode = .die;
        _ = fw_core.sbrk.trap(k_sbrk_incr);
        std.c._exit(k_child_returned);
    }

    const sa: std.posix.Sigaction = .{
        .handler = .{ .handler = deathWatchdog },
        .mask = std.posix.sigemptyset(),
        .flags = 0,
    };
    std.posix.sigaction(std.posix.SIG.ALRM, &sa, null);
    _ = std.c.alarm(k_death_watchdog_s);

    var status: c_int = 0;
    const waited = std.c.waitpid(pid, &status, 0);
    _ = std.c.alarm(0);

    if (waited < 0 and s_watchdog_fired.load(.acquire) != 0) {
        std.posix.kill(pid, std.posix.SIG.KILL) catch {};
        _ = std.c.waitpid(pid, &status, 0);
        return error.WatchdogExpired;
    }

    try std.testing.expectEqual(pid, waited);
    const ustatus: u32 = @bitCast(status);
    try std.testing.expect(std.c.W.IFSIGNALED(ustatus));
    try std.testing.expectEqual(std.posix.SIG.ABRT, std.c.W.TERMSIG(ustatus));
}
