// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_exception.c`.

const std = @import("std");
const c = @import("misc_part2_test_compat");

const k_scb_cfsr_addr: usize = 0xE000ED28;
const k_scb_hfsr_addr: usize = 0xE000ED2C;
const k_scb_dfsr_addr: usize = 0xE000ED30;
const k_scb_mmfar_addr: usize = 0xE000ED34;
const k_scb_bfar_addr: usize = 0xE000ED38;
const k_scb_afsr_addr: usize = 0xE000ED3C;
const k_scb_sfsr_addr: usize = 0xE000EDE4;
const k_scb_sfar_addr: usize = 0xE000EDE8;

const k_poison_cfsr: u32 = 0xC0FFEE00;
const k_poison_hfsr: u32 = 0xC0FFEE04;
const k_poison_dfsr: u32 = 0xC0FFEE08;
const k_poison_mmfar: u32 = 0xC0FFEE0C;
const k_poison_bfar: u32 = 0xC0FFEE10;
const k_poison_afsr: u32 = 0xC0FFEE14;
const k_poison_sfsr: u32 = 0xC0FFEE18;
const k_poison_sfar: u32 = 0xC0FFEE1C;
const k_sfsr_auviol_sfarvalid: u32 = 0x00000048;
const k_sfar_violating_addr: u32 = 0x30001234;
const k_exc_num_securefault: u32 = 7;

const TrapPayload = extern struct {
    hits: u32 = 0,
    first: c.ra8_exception_last_t = std.mem.zeroes(c.ra8_exception_last_t),
    second: c.ra8_exception_last_t = std.mem.zeroes(c.ra8_exception_last_t),
};

var s_trap_pipe_write_fd: c_int = -1;
var s_chain_hardfault: bool = false;
var s_trap_payload: TrapPayload = .{};

fn internalWriteAll(fd: c_int, bytes: []const u8) void {
    var sent: usize = 0;
    while (sent < bytes.len) {
        const n = std.c.write(fd, bytes.ptr + sent, bytes.len - sent);
        if (n <= 0) break;
        sent += @intCast(n);
    }
}

fn internalReadAll(fd: c_int, dst: []u8) usize {
    var got: usize = 0;
    while (got < dst.len) {
        const n = std.c.read(fd, dst.ptr + got, dst.len - got);
        if (n <= 0) break;
        got += @intCast(n);
    }
    return got;
}

export fn ra8_fatal_error(tag: [*c]const u8, message: [*c]const u8, err: u32) callconv(.c) noreturn {
    _ = tag;
    _ = message;
    _ = err;
    s_trap_payload.hits += 1;
    if (s_trap_payload.hits == 1) {
        s_trap_payload.first = c.g_ra8_exception_last;
    } else {
        s_trap_payload.second = c.g_ra8_exception_last;
    }
    if (s_chain_hardfault) {
        s_chain_hardfault = false;
        c.ra8_exception_report(null, 3);
    }
    if (s_trap_pipe_write_fd >= 0) {
        internalWriteAll(s_trap_pipe_write_fd, std.mem.asBytes(&s_trap_payload));
        _ = std.c.close(s_trap_pipe_write_fd);
    }
    std.c._exit(0);
}

fn internalRunTrappedChild(body: fn () void) !TrapPayload {
    var fds: [2]c_int = .{ -1, -1 };
    try std.testing.expectEqual(@as(c_int, 0), std.c.pipe(&fds));

    const pid = std.c.fork();
    try std.testing.expect(pid >= 0);

    if (pid == 0) {
        _ = std.c.close(fds[0]);
        s_trap_pipe_write_fd = fds[1];
        s_trap_payload = .{};
        body();
        std.c._exit(1);
    }

    _ = std.c.close(fds[1]);
    var payload: TrapPayload = .{};
    const dst = std.mem.asBytes(&payload);
    const got = internalReadAll(fds[0], dst);
    _ = std.c.close(fds[0]);

    var status: c_int = 0;
    const waited = std.c.waitpid(pid, &status, 0);
    try std.testing.expectEqual(pid, waited);
    const raw_status: u32 = @bitCast(status);
    try std.testing.expect(std.c.W.IFEXITED(raw_status));
    try std.testing.expectEqual(@as(u8, 0), std.c.W.EXITSTATUS(raw_status));
    try std.testing.expectEqual(dst.len, got);
    return payload;
}

fn internalReg32(addr: usize) *volatile u32 {
    return @ptrFromInt(addr);
}

test "ra8_exception_capture_diagnostics fills buffer" {
    c.ra8_fake_mmap_reset();

    internalReg32(k_scb_cfsr_addr).* = k_poison_cfsr;
    internalReg32(k_scb_hfsr_addr).* = k_poison_hfsr;
    internalReg32(k_scb_dfsr_addr).* = k_poison_dfsr;
    internalReg32(k_scb_mmfar_addr).* = k_poison_mmfar;
    internalReg32(k_scb_bfar_addr).* = k_poison_bfar;
    internalReg32(k_scb_afsr_addr).* = k_poison_afsr;
    internalReg32(k_scb_sfsr_addr).* = k_poison_sfsr;
    internalReg32(k_scb_sfar_addr).* = k_poison_sfar;

    var diag = std.mem.zeroes(c.ra8_exception_diagnostics_t);
    c.ra8_exception_capture_diagnostics(&diag);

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
    c.ra8_fake_mmap_reset();
    c.ra8_exception_capture_diagnostics(null);
}

fn internalChildWithFrame() void {
    c.ra8_fake_mmap_reset();
    s_chain_hardfault = false;
    const frame: c.ra8_exception_frame_t = .{
        .r0 = 0x01,
        .r1 = 0x02,
        .r2 = 0x03,
        .r3 = 0x04,
        .r12 = 0x05,
        .lr = 0x06,
        .pc = 0x07,
        .xpsr = 0x08,
    };
    c.ra8_exception_report(&frame, 3);
}

test "ra8_exception_report logs frame and halts via fatal" {
    const payload = try internalRunTrappedChild(internalChildWithFrame);
    try std.testing.expectEqual(@as(u32, 1), payload.hits);
}

fn internalChildNullFrame() void {
    c.ra8_fake_mmap_reset();
    s_chain_hardfault = false;
    c.ra8_exception_report(null, 2);
}

test "ra8_exception_report accepts NULL frame" {
    const payload = try internalRunTrappedChild(internalChildNullFrame);
    try std.testing.expectEqual(@as(u32, 1), payload.hits);
}

fn internalChildSecureFault() void {
    c.ra8_fake_mmap_reset();
    s_chain_hardfault = false;
    internalReg32(k_scb_sfsr_addr).* = k_sfsr_auviol_sfarvalid;
    internalReg32(k_scb_sfar_addr).* = k_sfar_violating_addr;
    const frame: c.ra8_exception_frame_t = .{
        .pc = 0x02001000,
        .lr = 0x02000FFF,
    };
    c.ra8_exception_report(&frame, k_exc_num_securefault);
}

test "ra8_exception_report exc 7 snapshots SFSR/SFAR" {
    const payload = try internalRunTrappedChild(internalChildSecureFault);
    try std.testing.expectEqual(@as(u32, 1), payload.hits);
    try std.testing.expectEqual(c.k_ra8_exc_magic_valid, payload.first.magic);
    try std.testing.expectEqual(@as(u32, 7), payload.first.exc_number);
    try std.testing.expectEqual(@as(u32, 0x00000048), payload.first.diag.sfsr);
    try std.testing.expectEqual(@as(u32, 0x30001234), payload.first.diag.sfar);
    try std.testing.expectEqual(@as(u32, 0x02001000), payload.first.frame.pc);
}

fn internalChildNmiCause() void {
    c.ra8_fake_mmap_reset();
    s_chain_hardfault = false;
    const nmisr: u32 = (@as(u32, 1) << 1) | (@as(u32, 1) << 14);
    const frame: c.ra8_exception_frame_t = .{
        .pc = 0x02002000,
    };
    c.ra8_exception_report_nmi(&frame, nmisr);
}

test "ra8_exception_report_nmi records the NMISR cause" {
    const nmisr: u32 = (@as(u32, 1) << 1) | (@as(u32, 1) << 14);
    const payload = try internalRunTrappedChild(internalChildNmiCause);
    try std.testing.expectEqual(@as(u32, 1), payload.hits);
    try std.testing.expectEqual(c.k_ra8_exc_magic_valid, payload.first.magic);
    try std.testing.expectEqual(@as(u32, 2), payload.first.exc_number);
    try std.testing.expectEqual(nmisr, payload.first.nmisr);
    try std.testing.expectEqual(@as(u32, 0x02002000), payload.first.frame.pc);
}

fn internalChildClearStaleNmi() void {
    c.ra8_fake_mmap_reset();
    s_chain_hardfault = true;
    c.ra8_exception_report_nmi(null, 0x00000001);
}

test "ra8_exception_report clears the staged NMI cause" {
    const payload = try internalRunTrappedChild(internalChildClearStaleNmi);
    try std.testing.expectEqual(@as(u32, 2), payload.hits);
    try std.testing.expectEqual(@as(u32, 0x00000001), payload.first.nmisr);
    try std.testing.expectEqual(@as(u32, 3), payload.second.exc_number);
    try std.testing.expectEqual(@as(u32, 0), payload.second.nmisr);
}
