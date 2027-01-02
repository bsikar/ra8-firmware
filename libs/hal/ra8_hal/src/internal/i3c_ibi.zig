//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! I3C HDR mode, IBI enable/read and target-mode open (RA8FW-826, the last
//! of ra8_i3c). Pure over a `regs` value; the exports live in
//! src/i3c_ibi.zig.

const ccc = @import("i3c_ccc.zig");
const xfer = @import("i3c_xfer.zig");

pub const off_bctl: usize = 0x14;
pub const off_nsdvad: usize = 0xB4;
pub const off_ntibivctl: usize = 0xB8;
pub const off_nibiqp: usize = 0x17C;
const ntst_ibiqeff: u32 = 0x4;
/// W0C flags in I3C NTST (HUM Ch 40.2.50 p 2498-2500, R01UH1065EJ):
/// TDBEF0(0), RDBFF0(1), IBIQEFF(2), CMDQEF(3), RSPQFF(4), TABTF(5),
/// TEF(9), RSQFF(20). Reserved bits must be written 0.
const ntst_w0c_mask: u32 = 0x0010_023F;
const bctl_slve: u32 = 0x0001_0000;
const bctl_buse: u32 = 0x8000_0000;

pub const hdr_sdr: u8 = 0;
pub const hdr_ddr: u8 = 1;
pub const hdr_ts: u8 = 2;

const type_interrupt: u8 = 0;
const type_hot_join: u8 = 1;
const type_main_request: u8 = 2;
const id_hot_join: u8 = 0x02;

/// `ra8_i3c_ibi_t`.
pub const Ibi = extern struct { address: u8 = 0, type: u8 = 0, payload_len: u8 = 0, payload: [8]u8 = @splat(0), last: u8 = 0 };

/// Neither SDR, DDR nor TS (`hdrModeInvalid`).
pub fn hdrModeInvalid(sdr: u32, ddr: u32, ts: u32, mode: u32) bool {
    return mode != sdr and mode != ddr and mode != ts;
}

/// Regular-transfer descriptor with the transfer mode in [27:26].
fn hdrWord(addr: u8, mode: u8) u32 {
    return xfer.xferWord(addr, false) | (@as(u32, mode & 0x3) << 26);
}

/// One descriptor word only, as the C did.
pub fn setHdr(regs: anytype, addr: u8, mode: u8) void {
    regs.write32(ccc.off_ncmdqp, hdrWord(addr, mode));
    ccc.clearCmdqEmpty(regs);
}

/// NTIBIVCTL.VLCNT = one accepted entry.
pub fn ibiEnable(regs: anytype) void {
    regs.write32(off_ntibivctl, 1);
}

/// Drop BUSE, set the static address valid, then enable SLVE.
pub fn targetOpen(regs: anytype, addr: u8) void {
    regs.write32(off_bctl, regs.read32(off_bctl) & ~bctl_buse);
    regs.write32(off_nsdvad, ((@as(u32, addr) << 16) & 0x007F_0000) | 0x8000_0000);
    regs.write32(off_bctl, regs.read32(off_bctl) | bctl_slve);
}

/// Classify by IBI_ST (bit 31) then the hot-join id.
fn ibiType(status: u32) u8 {
    if (status & 0x8000_0000 == 0) return type_interrupt;
    return if (@as(u8, @truncate(status >> 8)) == id_hot_join) type_hot_join else type_main_request;
}

/// False when the IBI queue is empty; otherwise decode one status word and
/// up to eight payload bytes, then clear IBIQEFF.
pub fn ibiRead(regs: anytype, out: *Ibi) bool {
    if (regs.read32(ccc.off_ntst) & ntst_ibiqeff == 0) return false;
    const status = regs.read32(off_nibiqp);
    const id: u8 = @truncate(status >> 8);
    const n: u8 = @min(@as(u8, @truncate(status)), out.payload.len);
    out.address = id >> 1;
    out.type = ibiType(status);
    out.payload_len = n;
    out.payload = @splat(0);
    if (n > 0) ccc.fifoRead(regs, out.payload[0..n]);
    out.last = @truncate((status >> 24) & 1);
    // Race-free W0C clear of IBIQEFF only (HUM Ch 40.2.50 p 2498-2500).
    regs.write32(ccc.off_ntst, ntst_w0c_mask & ~ntst_ibiqeff);
    return true;
}

const std = @import("std");
const ibi = @This();

/// Register cells by offset; NTDTBP0 reads pop `rx`; writes are logged.
const Regs = struct {
    bctl: u32 = 0,
    ntst: u32 = 0,
    nibiqp: u32 = 0,
    rx: []const u32 = &.{},
    log: [8][2]u32 = undefined,
    n: usize = 0,
    pub fn read32(self: *Regs, off: usize) u32 {
        return switch (off) {
            0x14 => self.bctl,
            0x1E0 => self.ntst,
            0x17C => self.nibiqp,
            else => blk: {
                const w = self.rx[0];
                self.rx = self.rx[1..];
                break :blk w;
            },
        };
    }
    pub fn write32(self: *Regs, off: usize, v: u32) void {
        switch (off) {
            0x14 => self.bctl = v,
            // NTST is write-0-to-clear in hardware (HUM Ch 40.2.50).
            0x1E0 => self.ntst &= v,
            else => {},
        }
        self.log[self.n] = .{ @intCast(off), v };
        self.n += 1;
    }
};

test "HDR mode check and descriptor word" {
    try std.testing.expect(!ibi.hdrModeInvalid(0, 1, 2, 2));
    try std.testing.expect(ibi.hdrModeInvalid(0, 1, 2, 3));
    try std.testing.expectEqual(@as(u32, 0xC809_0000), ibi.hdrWord(0x09, 2));
    var r = Regs{ .ntst = 0xFF };
    ibi.setHdr(&r, 0x09, 1);
    try std.testing.expectEqual(@as(usize, 2), r.n);
    try std.testing.expectEqual([2]u32{ 0x150, 0xC409_0000 }, r.log[0]);
    try std.testing.expectEqual(@as(u32, 0xF7), r.ntst);
}

test "IBI enable and target open" {
    var r = Regs{ .bctl = 0x8000_0001 };
    ibi.ibiEnable(&r);
    ibi.targetOpen(&r, 0x2A);
    try std.testing.expectEqual([2]u32{ 0xB8, 1 }, r.log[0]);
    try std.testing.expectEqual([2]u32{ 0x14, 0x0000_0001 }, r.log[1]);
    try std.testing.expectEqual([2]u32{ 0xB4, 0x802A_0000 }, r.log[2]);
    try std.testing.expectEqual(@as(u32, 0x0001_0001), r.bctl);
}

test "IBI type decode" {
    try std.testing.expectEqual(ibi.type_interrupt, ibi.ibiType(0x0000_0200));
    try std.testing.expectEqual(ibi.type_hot_join, ibi.ibiType(0x8000_0200));
    try std.testing.expectEqual(ibi.type_main_request, ibi.ibiType(0x8000_0400));
}

test "IBI read: empty queue, then a clamped payload" {
    var out: ibi.Ibi = undefined;
    var empty = Regs{};
    try std.testing.expect(!ibi.ibiRead(&empty, &out));
    var r = Regs{ .ntst = 0x7, .nibiqp = 0x0100_120A, .rx = &.{ 0x4433_2211, 0x8877_6655 } };
    try std.testing.expect(ibi.ibiRead(&r, &out));
    try std.testing.expectEqual(@as(u8, 0x09), out.address);
    try std.testing.expectEqual(ibi.type_interrupt, out.type);
    try std.testing.expectEqual(@as(u8, 8), out.payload_len);
    try std.testing.expectEqualSlices(u8, &.{ 0x11, 0x22, 0x33, 0x44, 0x55, 0x66, 0x77, 0x88 }, &out.payload);
    try std.testing.expectEqual(@as(u8, 1), out.last);
    try std.testing.expectEqual(@as(u32, 0x3), r.ntst);
    try std.testing.expectEqual([2]u32{ 0x1E0, ibi.ntst_w0c_mask & ~ibi.ntst_ibiqeff }, r.log[0]);
}

test "IBI read clears IBIQEFF with W0C mask preserving concurrent NTST flags" {
    var out: ibi.Ibi = undefined;
    // Only IBIQEFF is set initially; other W0C bits (e.g. RSPQFF, TEF, RSQFF)
    // are 0 and must receive 1 in the write word so concurrent flags are not wiped.
    var r = Regs{ .ntst = ibi.ntst_ibiqeff, .nibiqp = 0x0000_0200 };
    try std.testing.expect(ibi.ibiRead(&r, &out));
    try std.testing.expectEqual(@as(usize, 1), r.n);
    try std.testing.expectEqual([2]u32{ 0x1E0, ibi.ntst_w0c_mask & ~ibi.ntst_ibiqeff }, r.log[0]);
    try std.testing.expectEqual(@as(u32, 0), r.ntst);
}
