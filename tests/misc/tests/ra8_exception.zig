// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_exception`.

const std = @import("std");
const fw_core = @import("fw_core");
const arch = @import("fw_arch_armv8m");
const mocks = @import("ra8_test_mocks");

const scb_cfsr_addr: usize = 0xE000ED28;
const scb_hfsr_addr: usize = 0xE000ED2C;
const scb_dfsr_addr: usize = 0xE000ED30;
const scb_mmfar_addr: usize = 0xE000ED34;
const scb_bfar_addr: usize = 0xE000ED38;
const scb_afsr_addr: usize = 0xE000ED3C;
const scb_sfsr_addr: usize = 0xE000EDE4;
const scb_sfar_addr: usize = 0xE000EDE8;

const poison_cfsr: u32 = 0xC0FFEE00;
const poison_hfsr: u32 = 0xC0FFEE04;
const poison_dfsr: u32 = 0xC0FFEE08;
const poison_mmfar: u32 = 0xC0FFEE0C;
const poison_bfar: u32 = 0xC0FFEE10;
const poison_afsr: u32 = 0xC0FFEE14;
const poison_sfsr: u32 = 0xC0FFEE18;
const poison_sfar: u32 = 0xC0FFEE1C;
const sfsr_auviol_sfarvalid: u32 = 0x00000048;
const sfar_violating_addr: u32 = 0x30001234;
const exc_num_securefault: u32 = 7;

const TrapPayload = extern struct {
    hits: u32 = 0,
    first: arch.exception.Last = .{},
    second: arch.exception.Last = .{},
};

var trap_pipe_write_fd: std.posix.fd_t = -1;
var chain_hardfault: bool = false;
var trap_payload: TrapPayload = .{};

fn writeAll(fd: std.posix.fd_t, bytes: []const u8) void {
    var sent: usize = 0;
    while (sent < bytes.len) {
        const rc = std.os.linux.write(fd, bytes.ptr + sent, bytes.len - sent);
        if (std.os.linux.errno(rc) != .SUCCESS or rc == 0) break;
        sent += rc;
    }
}

fn readAll(fd: std.posix.fd_t, dst: []u8) usize {
    var got: usize = 0;
    while (got < dst.len) {
        const rc = std.os.linux.read(fd, dst.ptr + got, dst.len - got);
        if (std.os.linux.errno(rc) != .SUCCESS or rc == 0) break;
        got += rc;
    }
    return got;
}

fn trapFatalError(tag: [*:0]const u8, message: [*:0]const u8, err: u32) noreturn {
    _ = tag;
    _ = message;
    _ = err;
    trap_payload.hits += 1;
    if (trap_payload.hits == 1) {
        trap_payload.first = arch.exception.g_ra8_exception_last;
    } else {
        trap_payload.second = arch.exception.g_ra8_exception_last;
    }
    if (chain_hardfault) {
        chain_hardfault = false;
        arch.exception.ra8_exception_report(null, 3);
    }
    if (trap_pipe_write_fd >= 0) {
        writeAll(trap_pipe_write_fd, std.mem.asBytes(&trap_payload));
        _ = std.os.linux.close(trap_pipe_write_fd);
    }
    std.os.linux.exit_group(0);
}

fn runTrappedChild(body: fn () void) !TrapPayload {
    var fds: [2]std.posix.fd_t = .{ -1, -1 };
    try std.testing.expectEqual(std.os.linux.E.SUCCESS, std.os.linux.errno(std.os.linux.pipe(&fds)));

    const fork_rc = std.os.linux.fork();
    try std.testing.expectEqual(std.os.linux.E.SUCCESS, std.os.linux.errno(fork_rc));
    const pid: std.os.linux.pid_t = @intCast(fork_rc);

    if (pid == 0) {
        _ = std.os.linux.close(fds[0]);
        trap_pipe_write_fd = fds[1];
        arch.exception.setFatalErrorHook(&trapFatalError);
        trap_payload = .{};
        body();
        std.os.linux.exit_group(1);
    }

    _ = std.os.linux.close(fds[1]);
    var payload: TrapPayload = .{};
    const dst = std.mem.asBytes(&payload);
    const got = readAll(fds[0], dst);
    _ = std.os.linux.close(fds[0]);

    var status: i32 = 0;
    const wait_rc = std.os.linux.waitpid(pid, &status, 0);
    try std.testing.expectEqual(std.os.linux.E.SUCCESS, std.os.linux.errno(wait_rc));
    try std.testing.expectEqual(pid, @as(std.os.linux.pid_t, @intCast(wait_rc)));
    const raw_status: u32 = @bitCast(status);
    try std.testing.expect(std.posix.W.IFEXITED(raw_status));
    try std.testing.expectEqual(@as(u8, 0), std.posix.W.EXITSTATUS(raw_status));
    try std.testing.expectEqual(dst.len, got);
    return payload;
}

fn reg32(addr: usize) *volatile u32 {
    return @ptrFromInt(addr);
}

test "ra8_exception_capture_diagnostics fills buffer" {
    mocks.ra8_fake_mmap_reset();

    reg32(scb_cfsr_addr).* = poison_cfsr;
    reg32(scb_hfsr_addr).* = poison_hfsr;
    reg32(scb_dfsr_addr).* = poison_dfsr;
    reg32(scb_mmfar_addr).* = poison_mmfar;
    reg32(scb_bfar_addr).* = poison_bfar;
    reg32(scb_afsr_addr).* = poison_afsr;
    reg32(scb_sfsr_addr).* = poison_sfsr;
    reg32(scb_sfar_addr).* = poison_sfar;

    var diag: arch.exception.Diagnostics = .{};
    arch.exception.captureDiagnostics(&diag);

    try std.testing.expectEqual(@as(u32, 0xC0FFEE00), diag.cfsr);
    try std.testing.expectEqual(@as(u32, 0xC0FFEE04), diag.hfsr);
    try std.testing.expectEqual(@as(u32, 0xC0FFEE08), diag.dfsr);
    try std.testing.expectEqual(@as(u32, 0xC0FFEE0C), diag.mmfar);
    try std.testing.expectEqual(@as(u32, 0xC0FFEE10), diag.bfar);
    try std.testing.expectEqual(@as(u32, 0xC0FFEE14), diag.afsr);
    try std.testing.expectEqual(@as(u32, 0xC0FFEE18), diag.sfsr);
    try std.testing.expectEqual(@as(u32, 0xC0FFEE1C), diag.sfar);
}

test "ra8_exception_capture_diagnostics tolerates NULL" {
    mocks.ra8_fake_mmap_reset();
    arch.exception.captureDiagnostics(null);
}

fn childWithFrame() void {
    mocks.ra8_fake_mmap_reset();
    chain_hardfault = false;
    const frame: arch.exception.Frame = .{
        .r0 = 0x01,
        .r1 = 0x02,
        .r2 = 0x03,
        .r3 = 0x04,
        .r12 = 0x05,
        .lr = 0x06,
        .pc = 0x07,
        .xpsr = 0x08,
    };
    arch.exception.ra8_exception_report(&frame, 3);
}

test "ra8_exception_report logs frame and halts via fatal" {
    const payload = try runTrappedChild(childWithFrame);
    try std.testing.expectEqual(@as(u32, 1), payload.hits);
}

fn childNullFrame() void {
    mocks.ra8_fake_mmap_reset();
    chain_hardfault = false;
    arch.exception.ra8_exception_report(null, 2);
}

test "ra8_exception_report accepts NULL frame" {
    const payload = try runTrappedChild(childNullFrame);
    try std.testing.expectEqual(@as(u32, 1), payload.hits);
}

fn childSecureFault() void {
    mocks.ra8_fake_mmap_reset();
    chain_hardfault = false;
    reg32(scb_sfsr_addr).* = sfsr_auviol_sfarvalid;
    reg32(scb_sfar_addr).* = sfar_violating_addr;
    const frame: arch.exception.Frame = .{
        .pc = 0x02001000,
        .lr = 0x02000FFF,
    };
    arch.exception.ra8_exception_report(&frame, exc_num_securefault);
}

test "ra8_exception_report exc 7 snapshots SFSR/SFAR" {
    const payload = try runTrappedChild(childSecureFault);
    try std.testing.expectEqual(@as(u32, 1), payload.hits);
    try std.testing.expectEqual(fw_core.crashlog.exc_magic_valid, payload.first.magic);
    try std.testing.expectEqual(@as(u32, 7), payload.first.exc_number);
    try std.testing.expectEqual(@as(u32, 0x00000048), payload.first.diag.sfsr);
    try std.testing.expectEqual(@as(u32, 0x30001234), payload.first.diag.sfar);
    try std.testing.expectEqual(@as(u32, 0x02001000), payload.first.frame.pc);
}

fn childNmiCause() void {
    mocks.ra8_fake_mmap_reset();
    chain_hardfault = false;
    const nmisr: u32 = (@as(u32, 1) << 1) | (@as(u32, 1) << 14);
    const frame: arch.exception.Frame = .{
        .pc = 0x02002000,
    };
    arch.exception.ra8_exception_report_nmi(&frame, nmisr);
}

test "ra8_exception_report_nmi records the NMISR cause" {
    const nmisr: u32 = (@as(u32, 1) << 1) | (@as(u32, 1) << 14);
    const payload = try runTrappedChild(childNmiCause);
    try std.testing.expectEqual(@as(u32, 1), payload.hits);
    try std.testing.expectEqual(fw_core.crashlog.exc_magic_valid, payload.first.magic);
    try std.testing.expectEqual(@as(u32, 2), payload.first.exc_number);
    try std.testing.expectEqual(nmisr, payload.first.nmisr);
    try std.testing.expectEqual(@as(u32, 0x02002000), payload.first.frame.pc);
}

fn childClearStaleNmi() void {
    mocks.ra8_fake_mmap_reset();
    chain_hardfault = true;
    arch.exception.ra8_exception_report_nmi(null, 0x00000001);
}

test "ra8_exception_report clears the staged NMI cause" {
    const payload = try runTrappedChild(childClearStaleNmi);
    try std.testing.expectEqual(@as(u32, 2), payload.hits);
    try std.testing.expectEqual(@as(u32, 0x00000001), payload.first.nmisr);
    try std.testing.expectEqual(@as(u32, 3), payload.second.exc_number);
    try std.testing.expectEqual(@as(u32, 0), payload.second.nmisr);
}
