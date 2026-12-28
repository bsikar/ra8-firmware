// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_crashlog.c`.

const std = @import("std");
const c = @import("misc_part1_api");
const fw_core = @import("fw_core");

const k_crashlog_cfsr_usage_fault: u32 = 0x02000000;
const k_crashlog_crc_flip_mask: u32 = 0xFFFFFFFF;
const k_crashlog_magic_wrong: u32 = 0xDEADBEEF;

const TrapPayload = extern struct {
    peek_ok: u8 = 0,
    rec: fw_core.crashlog.Record = std.mem.zeroes(fw_core.crashlog.Record),
};

var s_trap_pipe_write_fd: std.posix.fd_t = -1;

export fn ra8_fatal_error(tag: ?[*:0]const u8, message: ?[*:0]const u8, err: u32) callconv(.c) noreturn {
    _ = tag;
    _ = message;
    _ = err;
    if (s_trap_pipe_write_fd >= 0) {
        var payload: TrapPayload = .{};
        if (fw_core.crashlog.peek(&payload.rec)) {
            payload.peek_ok = 1;
        }
        const bytes = std.mem.asBytes(&payload);
        var sent: usize = 0;
        while (sent < bytes.len) {
            const rc = std.os.linux.write(s_trap_pipe_write_fd, bytes.ptr + sent, bytes.len - sent);
            if (std.os.linux.errno(rc) != .SUCCESS or rc == 0) break;
            sent += rc;
        }
        _ = std.os.linux.close(s_trap_pipe_write_fd);
    }
    std.os.linux.exit_group(0);
}

fn internalMakeSynth(exc: u32, pc: u32) fw_core.crashlog.ExceptionLast {
    var s = std.mem.zeroes(fw_core.crashlog.ExceptionLast);
    s.magic = fw_core.crashlog.exc_magic_valid;
    s.exc_number = exc;
    s.frame.pc = pc;
    s.frame.lr = pc - 4;
    s.diag.cfsr = k_crashlog_cfsr_usage_fault;
    s.nmisr = 0;
    return s;
}

test "ra8_crashlog reads empty after wipe" {
    fw_core.crashlog.testWipe();

    var rec = std.mem.zeroes(fw_core.crashlog.Record);
    try std.testing.expect(!fw_core.crashlog.peek(&rec));
    try std.testing.expect(!fw_core.crashlog.safeModeRequested());
}

test "ra8_crashlog records and reads back a fault" {
    fw_core.crashlog.testWipe();

    const synth = internalMakeSynth(6, 0x0200ABCD);
    fw_core.crashlog.recordFault(&synth);

    var rec = std.mem.zeroes(fw_core.crashlog.Record);
    try std.testing.expect(fw_core.crashlog.peek(&rec));
    try std.testing.expectEqual(@as(u32, 6), rec.fault.exc_number);
    try std.testing.expectEqual(@as(u32, 0x0200ABCD), rec.fault.frame.pc);
    try std.testing.expectEqual(fw_core.crashlog.exc_magic_valid, rec.fault.magic);
    try std.testing.expectEqual(@as(u32, 1), rec.boot_loops);
    try std.testing.expectEqual(fw_core.crashlog.magic_valid, rec.magic);
}

test "ra8_crashlog tolerates NULL arguments" {
    fw_core.crashlog.testWipe();

    fw_core.crashlog.recordFault(null);
    var rec = std.mem.zeroes(fw_core.crashlog.Record);
    try std.testing.expect(!fw_core.crashlog.peek(&rec));
    try std.testing.expect(!fw_core.crashlog.peek(null));
}

test "ra8_crashlog boot_loops climbs across records" {
    fw_core.crashlog.testWipe();

    const synth = internalMakeSynth(3, 0x02000100);
    fw_core.crashlog.recordFault(&synth);
    fw_core.crashlog.recordFault(&synth);
    fw_core.crashlog.recordFault(&synth);

    var rec = std.mem.zeroes(fw_core.crashlog.Record);
    try std.testing.expect(fw_core.crashlog.peek(&rec));
    try std.testing.expectEqual(@as(u32, 3), rec.boot_loops);
}

test "ra8_crashlog boot_loops saturates at the ceiling" {
    fw_core.crashlog.testWipe();

    const synth = internalMakeSynth(5, 0x02000200);
    const k_overshoot: u32 = 300;
    for (0..k_overshoot) |_| {
        fw_core.crashlog.recordFault(&synth);
    }

    var rec = std.mem.zeroes(fw_core.crashlog.Record);
    try std.testing.expect(fw_core.crashlog.peek(&rec));
    try std.testing.expectEqual(@as(u32, 255), rec.boot_loops);
}

test "ra8_crashlog claim clears record and resets the guard" {
    fw_core.crashlog.testWipe();

    const synth = internalMakeSynth(4, 0x02000300);
    fw_core.crashlog.recordFault(&synth);
    fw_core.crashlog.recordFault(&synth);

    fw_core.crashlog.claim();
    var rec = std.mem.zeroes(fw_core.crashlog.Record);
    try std.testing.expect(!fw_core.crashlog.peek(&rec));

    fw_core.crashlog.recordFault(&synth);
    try std.testing.expect(fw_core.crashlog.peek(&rec));
    try std.testing.expectEqual(@as(u32, 1), rec.boot_loops);
}

test "ra8_crashlog safe mode latches above the threshold" {
    fw_core.crashlog.testWipe();

    const synth = internalMakeSynth(3, 0x02000400);
    for (0..fw_core.crashlog.loop_threshold) |_| {
        fw_core.crashlog.recordFault(&synth);
    }
    try std.testing.expect(!fw_core.crashlog.safeModeRequested());

    fw_core.crashlog.recordFault(&synth);
    try std.testing.expect(fw_core.crashlog.safeModeRequested());
}

test "ra8_crashlog_is_valid MC/DC (magic && crc)" {
    fw_core.crashlog.testWipe();

    const synth = internalMakeSynth(6, 0x02000500);
    fw_core.crashlog.recordFault(&synth);

    const raw = fw_core.crashlog.testRecord();
    var rec = std.mem.zeroes(fw_core.crashlog.Record);

    try std.testing.expect(fw_core.crashlog.peek(&rec));

    const good_magic = raw.*.magic;
    raw.*.magic = k_crashlog_magic_wrong;
    try std.testing.expect(!fw_core.crashlog.peek(&rec));

    raw.*.magic = good_magic;
    raw.*.crc = raw.*.crc ^ k_crashlog_crc_flip_mask;
    try std.testing.expect(!fw_core.crashlog.peek(&rec));
}

test "ra8_exception_report persists through the installed hook" {
    var fds: [2]std.posix.fd_t = .{ -1, -1 };
    try std.testing.expectEqual(std.os.linux.E.SUCCESS, std.os.linux.errno(std.os.linux.pipe(&fds)));

    const fork_rc = std.os.linux.fork();
    try std.testing.expectEqual(std.os.linux.E.SUCCESS, std.os.linux.errno(fork_rc));
    const pid: std.os.linux.pid_t = @intCast(fork_rc);

    if (pid == 0) {
        _ = std.os.linux.close(fds[0]);
        s_trap_pipe_write_fd = fds[1];

        c.ra8_fake_mmap_reset();
        fw_core.crashlog.testWipe();
        fw_core.crashlog.install();

        const frame: c.Ra8ExceptionFrame = .{
            .pc = 0x0200BEEF,
            .lr = 0x0200BEE0,
        };
        c.ra8_exception_report(&frame, 3);
    }

    _ = std.os.linux.close(fds[1]);
    var payload: TrapPayload = .{};
    const dst = std.mem.asBytes(&payload);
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
    try std.testing.expect(std.posix.W.IFEXITED(raw_status));
    try std.testing.expectEqual(@as(u8, 0), std.posix.W.EXITSTATUS(raw_status));

    try std.testing.expectEqual(dst.len, got);
    try std.testing.expectEqual(@as(u8, 1), payload.peek_ok);
    try std.testing.expectEqual(@as(u32, 3), payload.rec.fault.exc_number);
    try std.testing.expectEqual(@as(u32, 0x0200BEEF), payload.rec.fault.frame.pc);
    try std.testing.expectEqual(@as(u32, 1), payload.rec.boot_loops);
}
