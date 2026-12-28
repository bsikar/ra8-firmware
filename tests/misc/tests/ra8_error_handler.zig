// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_error_handler.c`.

const std = @import("std");
const c = @import("misc_part2_api");

const k_fatal_error_code: u32 = 0xDEADBEEF;

fn internalExpectFatalTrap(tag: [*:0]const u8, message: [*:0]const u8, err_code: u32) !void {
    const fork_rc = std.os.linux.fork();
    try std.testing.expectEqual(std.os.linux.E.SUCCESS, std.os.linux.errno(fork_rc));
    const pid: std.os.linux.pid_t = @intCast(fork_rc);

    if (pid == 0) {
        c.ra8_fake_mmap_reset();
        c.ra8_fatal_error(tag, message, err_code);
    }

    var status: i32 = 0;
    const wait_rc = std.os.linux.waitpid(pid, &status, 0);
    try std.testing.expectEqual(std.os.linux.E.SUCCESS, std.os.linux.errno(wait_rc));
    try std.testing.expectEqual(pid, @as(std.os.linux.pid_t, @intCast(wait_rc)));
    const raw_status: u32 = @bitCast(status);
    try std.testing.expect(std.posix.W.IFSIGNALED(raw_status));
}

test "ra8_fatal_error executes body then traps" {
    try internalExpectFatalTrap("TEST", "fatal message", @as(u32, c.k_ra8_err_hw_error));
}

test "ra8_fatal_error with err=0" {
    try internalExpectFatalTrap("ASSERT", "zero err", 0);
}

test "ra8_fatal_error with large err" {
    try internalExpectFatalTrap("FAULT", "huge err", k_fatal_error_code);
}

test "RA8_BOOT_REQUIRE continues on success" {
    c.ra8_fake_mmap_reset();
    var eval_count: i32 = 0;
    var reached: i32 = 0;

    const boot_rc: c.Ra8Err = blk: {
        eval_count += 1;
        break :blk c.k_ra8_ok;
    };
    if (c.ra8_err_is_error(boot_rc)) {
        c.ra8_fatal_error("BOOT", "healthy_step", @as(u32, boot_rc));
    }
    reached = 1;

    try std.testing.expectEqual(@as(i32, 1), eval_count);
    try std.testing.expectEqual(@as(i32, 1), reached);
}

test "RA8_BOOT_REQUIRE halts on error" {
    var fds: [2]std.posix.fd_t = .{ -1, -1 };
    try std.testing.expectEqual(std.os.linux.E.SUCCESS, std.os.linux.errno(std.os.linux.pipe(&fds)));

    const fork_rc = std.os.linux.fork();
    try std.testing.expectEqual(std.os.linux.E.SUCCESS, std.os.linux.errno(fork_rc));
    const pid: std.os.linux.pid_t = @intCast(fork_rc);

    if (pid == 0) {
        _ = std.os.linux.close(fds[0]);
        c.ra8_fake_mmap_reset();

        var eval_count: i32 = 0;
        const boot_rc: c.Ra8Err = blk: {
            eval_count += 1;
            break :blk c.k_ra8_err_hw_error;
        };

        const bytes = std.mem.asBytes(&eval_count);
        var sent: usize = 0;
        while (sent < bytes.len) {
            const rc = std.os.linux.write(fds[1], bytes.ptr + sent, bytes.len - sent);
            if (std.os.linux.errno(rc) != .SUCCESS or rc == 0) break;
            sent += rc;
        }
        _ = std.os.linux.close(fds[1]);

        if (c.ra8_err_is_error(boot_rc)) {
            c.ra8_fatal_error("BOOT", "failing_step", @as(u32, boot_rc));
        }
        std.os.linux.exit_group(1);
    }

    _ = std.os.linux.close(fds[1]);
    var eval_count: i32 = 0;
    const dst = std.mem.asBytes(&eval_count);
    var got: usize = 0;
    while (got < dst.len) {
        const rc = std.os.linux.read(fds[0], dst.ptr + got, dst.len - got);
        if (std.os.linux.errno(rc) != .SUCCESS or rc == 0) break;
        got += rc;
    }
    _ = std.os.linux.close(fds[0]);

    var status: i32 = 0;
    const wait_rc = std.os.linux.waitpid(pid, &status, 0);
    try std.testing.expectEqual(std.os.linux.E.SUCCESS, std.os.linux.errno(wait_rc));
    try std.testing.expectEqual(pid, @as(std.os.linux.pid_t, @intCast(wait_rc)));
    const raw_status: u32 = @bitCast(status);
    try std.testing.expect(std.posix.W.IFSIGNALED(raw_status));
    try std.testing.expectEqual(dst.len, got);
    try std.testing.expectEqual(@as(i32, 1), eval_count);
}
