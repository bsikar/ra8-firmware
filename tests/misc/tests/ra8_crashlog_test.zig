// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_crashlog.c`.

const std = @import("std");
const c = @import("c");

const k_crashlog_cfsr_usage_fault: u32 = 0x02000000;
const k_crashlog_crc_flip_mask: u32 = 0xFFFFFFFF;
const k_crashlog_magic_wrong: u32 = 0xDEADBEEF;

const TrapPayload = extern struct {
    peek_ok: u8 = 0,
    rec: c.ra8_crashlog_record_t = std.mem.zeroes(c.ra8_crashlog_record_t),
};

var s_trap_pipe_write_fd: c_int = -1;

export fn ra8_fatal_error(tag: [*c]const u8, message: [*c]const u8, err: u32) callconv(.c) noreturn {
    _ = tag;
    _ = message;
    _ = err;
    if (s_trap_pipe_write_fd >= 0) {
        var payload: TrapPayload = .{};
        if (c.ra8_crashlog_peek(&payload.rec)) {
            payload.peek_ok = 1;
        }
        const bytes = std.mem.asBytes(&payload);
        var sent: usize = 0;
        while (sent < bytes.len) {
            const n = std.c.write(s_trap_pipe_write_fd, bytes.ptr + sent, bytes.len - sent);
            if (n <= 0) break;
            sent += @intCast(n);
        }
        _ = std.c.close(s_trap_pipe_write_fd);
    }
    std.c._exit(0);
}

fn internalMakeSynth(exc: u32, pc: u32) c.ra8_exception_last_t {
    var s = std.mem.zeroes(c.ra8_exception_last_t);
    s.magic = c.k_ra8_exc_magic_valid;
    s.exc_number = exc;
    s.frame.pc = pc;
    s.frame.lr = pc - 4;
    s.diag.cfsr = k_crashlog_cfsr_usage_fault;
    s.nmisr = 0;
    return s;
}

test "ra8_crashlog reads empty after wipe" {
    c.ra8_crashlog_test_wipe();

    var rec = std.mem.zeroes(c.ra8_crashlog_record_t);
    try std.testing.expect(!c.ra8_crashlog_peek(&rec));
    try std.testing.expect(!c.ra8_crashlog_safe_mode_requested());
}

test "ra8_crashlog records and reads back a fault" {
    c.ra8_crashlog_test_wipe();

    const synth = internalMakeSynth(6, 0x0200ABCD);
    c.ra8_crashlog_record_fault(&synth);

    var rec = std.mem.zeroes(c.ra8_crashlog_record_t);
    try std.testing.expect(c.ra8_crashlog_peek(&rec));
    try std.testing.expectEqual(@as(u32, 6), rec.fault.exc_number);
    try std.testing.expectEqual(@as(u32, 0x0200ABCD), rec.fault.frame.pc);
    try std.testing.expectEqual(c.k_ra8_exc_magic_valid, rec.fault.magic);
    try std.testing.expectEqual(@as(u32, 1), rec.boot_loops);
    try std.testing.expectEqual(c.k_ra8_crashlog_magic_valid, rec.magic);
}

test "ra8_crashlog tolerates NULL arguments" {
    c.ra8_crashlog_test_wipe();

    c.ra8_crashlog_record_fault(null);
    var rec = std.mem.zeroes(c.ra8_crashlog_record_t);
    try std.testing.expect(!c.ra8_crashlog_peek(&rec));
    try std.testing.expect(!c.ra8_crashlog_peek(null));
}

test "ra8_crashlog boot_loops climbs across records" {
    c.ra8_crashlog_test_wipe();

    const synth = internalMakeSynth(3, 0x02000100);
    c.ra8_crashlog_record_fault(&synth);
    c.ra8_crashlog_record_fault(&synth);
    c.ra8_crashlog_record_fault(&synth);

    var rec = std.mem.zeroes(c.ra8_crashlog_record_t);
    try std.testing.expect(c.ra8_crashlog_peek(&rec));
    try std.testing.expectEqual(@as(u32, 3), rec.boot_loops);
}

test "ra8_crashlog boot_loops saturates at the ceiling" {
    c.ra8_crashlog_test_wipe();

    const synth = internalMakeSynth(5, 0x02000200);
    const k_overshoot: u32 = 300;
    for (0..k_overshoot) |_| {
        c.ra8_crashlog_record_fault(&synth);
    }

    var rec = std.mem.zeroes(c.ra8_crashlog_record_t);
    try std.testing.expect(c.ra8_crashlog_peek(&rec));
    try std.testing.expectEqual(@as(u32, 255), rec.boot_loops);
}

test "ra8_crashlog claim clears record and resets the guard" {
    c.ra8_crashlog_test_wipe();

    const synth = internalMakeSynth(4, 0x02000300);
    c.ra8_crashlog_record_fault(&synth);
    c.ra8_crashlog_record_fault(&synth);

    c.ra8_crashlog_claim();
    var rec = std.mem.zeroes(c.ra8_crashlog_record_t);
    try std.testing.expect(!c.ra8_crashlog_peek(&rec));

    c.ra8_crashlog_record_fault(&synth);
    try std.testing.expect(c.ra8_crashlog_peek(&rec));
    try std.testing.expectEqual(@as(u32, 1), rec.boot_loops);
}

test "ra8_crashlog safe mode latches above the threshold" {
    c.ra8_crashlog_test_wipe();

    const synth = internalMakeSynth(3, 0x02000400);
    for (0..c.k_ra8_crashlog_loop_threshold) |_| {
        c.ra8_crashlog_record_fault(&synth);
    }
    try std.testing.expect(!c.ra8_crashlog_safe_mode_requested());

    c.ra8_crashlog_record_fault(&synth);
    try std.testing.expect(c.ra8_crashlog_safe_mode_requested());
}

test "ra8_crashlog_is_valid MC/DC (magic && crc)" {
    c.ra8_crashlog_test_wipe();

    const synth = internalMakeSynth(6, 0x02000500);
    c.ra8_crashlog_record_fault(&synth);

    const raw = c.ra8_crashlog_test_record();
    var rec = std.mem.zeroes(c.ra8_crashlog_record_t);

    try std.testing.expect(c.ra8_crashlog_peek(&rec));

    const good_magic = raw.*.magic;
    raw.*.magic = k_crashlog_magic_wrong;
    try std.testing.expect(!c.ra8_crashlog_peek(&rec));

    raw.*.magic = good_magic;
    raw.*.crc = raw.*.crc ^ k_crashlog_crc_flip_mask;
    try std.testing.expect(!c.ra8_crashlog_peek(&rec));
}

test "ra8_exception_report persists through the installed hook" {
    var fds: [2]c_int = .{ -1, -1 };
    try std.testing.expectEqual(@as(c_int, 0), std.c.pipe(&fds));

    const pid = std.c.fork();
    try std.testing.expect(pid >= 0);

    if (pid == 0) {
        _ = std.c.close(fds[0]);
        s_trap_pipe_write_fd = fds[1];

        c.ra8_fake_mmap_reset();
        c.ra8_crashlog_test_wipe();
        c.ra8_crashlog_install();

        const frame: c.ra8_exception_frame_t = .{
            .pc = 0x0200BEEF,
            .lr = 0x0200BEE0,
        };
        c.ra8_exception_report(&frame, 3);
    }

    _ = std.c.close(fds[1]);
    var payload: TrapPayload = .{};
    const dst = std.mem.asBytes(&payload);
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
    try std.testing.expect(std.c.W.IFEXITED(raw_status));
    try std.testing.expectEqual(@as(u8, 0), std.c.W.EXITSTATUS(raw_status));

    try std.testing.expectEqual(dst.len, got);
    try std.testing.expectEqual(@as(u8, 1), payload.peek_ok);
    try std.testing.expectEqual(@as(u32, 3), payload.rec.fault.exc_number);
    try std.testing.expectEqual(@as(u32, 0x0200BEEF), payload.rec.fault.frame.pc);
    try std.testing.expectEqual(@as(u32, 1), payload.rec.boot_loops);
}
