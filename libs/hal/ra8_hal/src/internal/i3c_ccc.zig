//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! I3C dynamic address assignment and CCC send/receive (RA8FW-822, was part
//! of ra8_i3c). Pure: the I3C block comes in as a `regs` value
//! (read32/write32 by offset); the exports live in src/i3c_ccc.zig.

pub const off_ncmdqp: usize = 0x150;
pub const off_ntdtbp0: usize = 0x158;
pub const off_ntst: usize = 0x1E0;
/// NTST.TDBEF0 (bit 0): Normal Transmit Data Buffer Empty Flag 0 (RA8FW-2461).
pub const ntst_tdbef0: u32 = 1 << 0;
/// NTST.RDBFF0 (bit 1): Normal Receive Data Buffer Full Flag 0 (RA8FW-2461).
pub const ntst_rdbff0: u32 = 1 << 1;
pub const ntst_cmdqef: u32 = 0x8;
pub const fifo_poll_limit: u32 = 100_000;

pub const ccc_rstdaa: u8 = 0x06;
pub const ccc_entdaa: u8 = 0x07;
pub const ccc_setdasa: u8 = 0x87;
pub const ccc_direct: u8 = 0x80;
pub const addr_mask: u8 = 0x7F;
pub const max_targets: u8 = 8;
pub const immediate_max: usize = 4;

const attr_immed: u32 = 1;
const attr_addr_assgn: u32 = 2;
const roc_toc: u32 = (1 << 30) | (1 << 31);

/// `ra8_i3c_daa_target_t`.
pub const Target = extern struct { pid: [6]u8 = @splat(0), bcr: u8 = 0, dcr: u8 = 0, dynamic_address: u8 = 0 };

/// CCC command descriptor (FSP I3C_CMD_DESC_*): CP, opcode [14:7], device
/// index [22:16], RnW, response and STOP on completion.
fn cccWord(ccc: u8, addr: u8, rnw: bool) u32 {
    return (1 << 15) | (@as(u32, ccc) << 7) | (@as(u32, addr & addr_mask) << 16) | (@as(u32, @intFromBool(rnw)) << 29) | roc_toc;
}

fn entdaaWord(count: u8) u32 {
    return attr_addr_assgn | (@as(u32, ccc_entdaa) << 7) | (@as(u32, count & 0x0F) << 26) | roc_toc;
}

fn immedWord(cmd: u32, len: usize) u32 {
    return cmd | attr_immed | ((@as(u32, @intCast(len)) & 0x07) << 23);
}

/// Bytes packed LSB-first into one word (the immediate payload and the
/// FIFO tail).
pub fn pack(bytes: []const u8) u32 {
    var w: u32 = 0;
    for (bytes, 0..) |b, i| w |= @as(u32, b) << @intCast(i * 8);
    return w;
}

fn waitNtstFlag(regs: anytype, mask: u32) void {
    var spin: u32 = 0;
    while (spin < fifo_poll_limit and (regs.read32(off_ntst) & mask) == 0) : (spin += 1) {}
}

pub fn fifoWrite(regs: anytype, data: []const u8) void {
    var i: usize = 0;
    while (i < data.len) : (i += 4) {
        waitNtstFlag(regs, ntst_tdbef0);
        regs.write32(off_ntdtbp0, pack(data[i..@min(i + 4, data.len)]));
    }
}

pub fn fifoRead(regs: anytype, out: []u8) void {
    var i: usize = 0;
    while (i < out.len) : (i += 4) {
        waitNtstFlag(regs, ntst_rdbff0);
        const w = regs.read32(off_ntdtbp0);
        for (out[i..@min(i + 4, out.len)], 0..) |*b, k| b.* = @truncate(w >> @intCast(k * 8));
    }
}

pub fn push(regs: anytype, w0: u32, w1: u32) void {
    regs.write32(off_ncmdqp, w0);
    regs.write32(off_ncmdqp, w1);
}

pub fn clearCmdqEmpty(regs: anytype) void {
    regs.write32(off_ntst, regs.read32(off_ntst) & ~ntst_cmdqef);
}

/// ENTDAA: each accepted target answers PID(6) + BCR + DCR, drained in
/// order; dynamic_address stays as the caller set it.
pub fn daa(regs: anytype, targets: []Target) void {
    push(regs, entdaaWord(@intCast(targets.len)), 0);
    for (targets) |*t| {
        var raw: [8]u8 = undefined;
        fifoRead(regs, &raw);
        t.pid = raw[0..6].*;
        t.bcr = raw[6];
        t.dcr = raw[7];
    }
    clearCmdqEmpty(regs);
}

/// SETDASA: one immediate byte, the new dynamic address.
pub fn setdasa(regs: anytype, static_addr: u8, dynamic_addr: u8) void {
    push(regs, immedWord(cccWord(ccc_setdasa, static_addr, false), 1), dynamic_addr);
    clearCmdqEmpty(regs);
}

/// RSTDAA: payload-less broadcast.
pub fn rstdaa(regs: anytype) void {
    push(regs, cccWord(ccc_rstdaa, 0, false), 0);
    clearCmdqEmpty(regs);
}

/// Up to four bytes ride in the descriptor; longer payloads declare the
/// length in [31:16] and go through NTDTBP0.
pub fn send(regs: anytype, ccc: u8, addr: u8, payload: []const u8) void {
    const cmd = cccWord(ccc, addr, false);
    if (payload.len <= immediate_max) {
        push(regs, immedWord(cmd, payload.len), pack(payload));
    } else {
        push(regs, cmd, @as(u32, @intCast(payload.len)) << 16);
        fifoWrite(regs, payload);
    }
    clearCmdqEmpty(regs);
}

pub fn recv(regs: anytype, ccc: u8, addr: u8, buf: []u8) void {
    push(regs, cccWord(ccc, addr, true), @as(u32, @intCast(buf.len)) << 16);
    fifoRead(regs, buf);
    clearCmdqEmpty(regs);
}

const std = @import("std");
const test_sut = @This();

/// NCMDQP/NTDTBP0 writes are logged; NTDTBP0 reads pop `rx`; NTST is a cell.
const Regs = struct {
    log: [16][2]u32 = undefined,
    n: usize = 0,
    rx: []const u32 = &.{},
    ntst: u32 = 0xFF,
    pub fn read32(self: *Regs, off: usize) u32 {
        if (off == test_sut.off_ntst) return self.ntst;
        const w = self.rx[0];
        self.rx = self.rx[1..];
        return w;
    }
    pub fn write32(self: *Regs, off: usize, v: u32) void {
        if (off == test_sut.off_ntst) {
            self.ntst = v;
            return;
        }
        self.log[self.n] = .{ @intCast(off), v };
        self.n += 1;
    }
};

fn expectLog(r: *const Regs, want: []const [2]u32) !void {
    try std.testing.expectEqual(want.len, r.n);
    for (want, 0..) |w, i| try std.testing.expectEqual(w, r.log[i]);
    try std.testing.expectEqual(@as(u32, 0xF7), r.ntst);
}

test "CCC and ENTDAA descriptor words" {
    try std.testing.expectEqual(@as(u32, 0xC000_8300), test_sut.cccWord(0x06, 0, false));
    try std.testing.expectEqual(@as(u32, 0xE042_C380), test_sut.cccWord(0x87, 0x42, true));
    try std.testing.expectEqual(@as(u32, 0xCC00_0382), test_sut.entdaaWord(3));
}

test "DAA drains PID, BCR and DCR per target and keeps the address" {
    var r = Regs{ .rx = &.{ 0x4433_2211, 0x7766_6655, 0x0D0C_0B0A, 0x2120_0F0E } };
    var t = [_]test_sut.Target{ .{ .pid = @splat(0), .bcr = 0, .dcr = 0, .dynamic_address = 0x09 }, .{ .pid = @splat(0), .bcr = 0, .dcr = 0, .dynamic_address = 0x0A } };
    test_sut.daa(&r, &t);
    try expectLog(&r, &.{ .{ 0x150, test_sut.entdaaWord(2) }, .{ 0x150, 0 } });
    try std.testing.expectEqualSlices(u8, &.{ 0x11, 0x22, 0x33, 0x44, 0x55, 0x66 }, &t[0].pid);
    try std.testing.expectEqual(@as(u8, 0x66), t[0].bcr);
    try std.testing.expectEqual(@as(u8, 0x77), t[0].dcr);
    try std.testing.expectEqualSlices(u8, &.{ 0x0A, 0x0B, 0x0C, 0x0D, 0x0E, 0x0F }, &t[1].pid);
    try std.testing.expectEqual(@as(u8, 0x0A), t[1].dynamic_address);
}

test "SETDASA sends one immediate byte, RSTDAA a bare broadcast" {
    var r = Regs{};
    test_sut.setdasa(&r, 0x50, 0x09);
    try expectLog(&r, &.{ .{ 0x150, test_sut.cccWord(0x87, 0x50, false) | 1 | (1 << 23) }, .{ 0x150, 0x09 } });
    var z = Regs{};
    test_sut.rstdaa(&z);
    try expectLog(&z, &.{ .{ 0x150, test_sut.cccWord(0x06, 0, false) }, .{ 0x150, 0 } });
}

test "send packs up to four bytes in the descriptor, longer through the FIFO" {
    var r = Regs{};
    test_sut.send(&r, 0x9A, 0x11, &.{ 1, 2, 3 });
    try expectLog(&r, &.{ .{ 0x150, test_sut.cccWord(0x9A, 0x11, false) | 1 | (3 << 23) }, .{ 0x150, 0x0003_0201 } });
    var f = Regs{};
    test_sut.send(&f, 0x9A, 0x11, &.{ 1, 2, 3, 4, 5, 6 });
    try expectLog(&f, &.{
        .{ 0x150, test_sut.cccWord(0x9A, 0x11, false) },
        .{ 0x150, 6 << 16 },
        .{ 0x158, 0x0403_0201 },
        .{ 0x158, 0x0000_0605 },
    });
}

test "recv declares the length and reads the FIFO" {
    var r = Regs{ .rx = &.{ 0x4433_2211, 0x0000_0055 } };
    var buf: [5]u8 = undefined;
    test_sut.recv(&r, 0x8B, 0x21, &buf);
    try expectLog(&r, &.{ .{ 0x150, test_sut.cccWord(0x8B, 0x21, true) }, .{ 0x150, 5 << 16 } });
    try std.testing.expectEqualSlices(u8, &.{ 0x11, 0x22, 0x33, 0x44, 0x55 }, &buf);
}

test "cccWord and entdaaWord mask addr and count to their descriptor bitfields" {
    try std.testing.expectEqual(test_sut.cccWord(0x06, 0x7F, false), test_sut.cccWord(0x06, 0xFF, false));
    try std.testing.expectEqual(test_sut.entdaaWord(0x0F), test_sut.entdaaWord(0xFF));
}

test "fifoWrite and fifoRead poll NTST.TDBEF0/RDBFF0 before touching NTDTBP0 (RA8FW-2461)" {
    const PollRegs = struct {
        tx_polls: u32 = 0,
        rx_polls: u32 = 0,
        wrote: u32 = 0,
        pub fn read32(self: *@This(), off: usize) u32 {
            if (off == test_sut.off_ntst) {
                if (self.tx_polls < 2) {
                    self.tx_polls += 1;
                    return 0;
                }
                if (self.wrote != 0 and self.rx_polls < 2) {
                    self.rx_polls += 1;
                    return test_sut.ntst_tdbef0;
                }
                return test_sut.ntst_tdbef0 | test_sut.ntst_rdbff0;
            }
            return 0x4433_2211;
        }
        pub fn write32(self: *@This(), off: usize, v: u32) void {
            if (off == test_sut.off_ntdtbp0) self.wrote = v;
        }
    };
    var r = PollRegs{};
    test_sut.fifoWrite(&r, &.{ 0xAA, 0xBB, 0xCC, 0xDD });
    try std.testing.expectEqual(@as(u32, 2), r.tx_polls);
    try std.testing.expectEqual(@as(u32, 0xDDCC_BBAA), r.wrote);
    var out: [4]u8 = @splat(0);
    test_sut.fifoRead(&r, &out);
    try std.testing.expectEqual(@as(u32, 2), r.rx_polls);
    try std.testing.expectEqualSlices(u8, &.{ 0x11, 0x22, 0x33, 0x44 }, &out);
}
