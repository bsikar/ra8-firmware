// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_error_handler.c`.

const std = @import("std");
const c = @import("misc_part2_test_compat");

const k_fatal_error_code: u32 = 0xDEADBEEF;

fn internalExpectFatalTrap(tag: [*:0]const u8, message: [*:0]const u8, err_code: u32) !void {
    const pid = std.c.fork();
    try std.testing.expect(pid >= 0);

    if (pid == 0) {
        c.ra8_fake_mmap_reset();
        c.ra8_fatal_error(tag, message, err_code);
    }

    var status: c_int = 0;
    const waited = std.c.waitpid(pid, &status, 0);
    try std.testing.expectEqual(pid, waited);
    const raw_status: u32 = @bitCast(status);
    try std.testing.expect(std.c.W.IFSIGNALED(raw_status));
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

    const boot_rc: c.ra8_err_t = blk: {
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
    var fds: [2]c_int = .{ -1, -1 };
    try std.testing.expectEqual(@as(c_int, 0), std.c.pipe(&fds));

    const pid = std.c.fork();
    try std.testing.expect(pid >= 0);

    if (pid == 0) {
        _ = std.c.close(fds[0]);
        c.ra8_fake_mmap_reset();

        var eval_count: i32 = 0;
        const boot_rc: c.ra8_err_t = blk: {
            eval_count += 1;
            break :blk c.k_ra8_err_hw_error;
        };

        const bytes = std.mem.asBytes(&eval_count);
        var sent: usize = 0;
        while (sent < bytes.len) {
            const n = std.c.write(fds[1], bytes.ptr + sent, bytes.len - sent);
            if (n <= 0) break;
            sent += @intCast(n);
        }
        _ = std.c.close(fds[1]);

        if (c.ra8_err_is_error(boot_rc)) {
            c.ra8_fatal_error("BOOT", "failing_step", @as(u32, boot_rc));
        }
        std.c._exit(1);
    }

    _ = std.c.close(fds[1]);
    var eval_count: i32 = 0;
    const dst = std.mem.asBytes(&eval_count);
    var got: usize = 0;
    while (got < dst.len) {
        const n = std.c.read(fds[0], dst.ptr + got, dst.len - got);
        if (n <= 0) break;
        got += @intCast(n);
    }
    _ = std.c.close(fds[0]);

    var status: c_int = 0;
    const waited = std.c.waitpid(pid, &status, 0);
    try std.testing.expectEqual(pid, waited);
    const raw_status: u32 = @bitCast(status);
    try std.testing.expect(std.c.W.IFSIGNALED(raw_status));
    try std.testing.expectEqual(dst.len, got);
    try std.testing.expectEqual(@as(i32, 1), eval_count);
}
