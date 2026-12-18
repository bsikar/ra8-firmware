//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! XSPI manual-command core plus RDSR / RDID (RA8FW-869, was part of
//! ra8_xspi_flash.c). Exports live in src/xspi_cmd_abi.zig. Mirrors FSP
//! r_ospi_b_direct_transfer. HUM Ch 44 p 2986.

pub const off_cdctl0: usize = 0x070;
pub const off_cdbuf: usize = 0x080;
pub const off_intc: usize = 0x194;
pub const off_ints: usize = 0x190;
const cdctl0_trreq: u32 = 1 << 0;
pub const ints_cmdcmp: u32 = 1 << 0;
/// `k_ra8_xspi_cmd_spin`: CMDCMP poll budget.
pub const cmd_spin: u32 = 50000;
pub const op_read_status: u8 = 0x05;
pub const op_read_id: u8 = 0x9F;
pub const hw_timeout: u16 = 0x203;

/// CDBUF slot 0 words: CDT, CDA, CDD0, CDD1.
pub fn cdbuf(word: usize) usize {
    return off_cdbuf + word * 4;
}

/// CMDSIZE[1:0], ADDSIZE[4:2], DATASIZE[8:5], TRTYPE[15], CMD[31:16]. A
/// 1-byte opcode sits in CMD's upper byte. CMDSIZE 3 encodes CMD = 0 (the
/// C shift was undefined there; no caller uses it).
pub fn makeCdt(opcode: u8, cmd_bytes: u8, addr_bytes: u8, data_bytes: u8, is_write: u8) u32 {
    const size: u32 = cmd_bytes & 0x3;
    const cmd_word: u32 = if (size > 2) 0 else (@as(u32, opcode) << @intCast(8 * (2 - size))) & 0xFFFF;
    return size |
        (@as(u32, addr_bytes & 0x7) << 2) |
        (@as(u32, data_bytes & 0xF) << 5) |
        (@as(u32, is_write & 0x1) << 15) |
        (cmd_word << 16);
}

/// Poll CMDCMP, then clear every pending status bit (INTC = INTS).
pub fn waitDone(regs: anytype) u16 {
    var i: u32 = 0;
    while (i < cmd_spin) : (i += 1) {
        if (regs.poll(i, (regs.read(off_ints) & ints_cmdcmp) != 0)) {
            regs.write(off_intc, regs.read(off_ints));
            return 0;
        }
    }
    return hw_timeout;
}

pub fn kick(regs: anytype) u16 {
    regs.write(off_cdctl0, regs.read(off_cdctl0) | cdctl0_trreq);
    return waitDone(regs);
}

/// 1-byte opcode, no address, `resp_bytes` read back into CDD0/CDD1.
pub fn issue(regs: anytype, opcode: u8, resp_bytes: u8) u16 {
    regs.write(cdbuf(0), makeCdt(opcode, 1, 0, resp_bytes, 0));
    regs.write(cdbuf(1), 0);
    regs.write(cdbuf(2), 0);
    regs.write(cdbuf(3), 0);
    return kick(regs);
}

pub fn readStatus(regs: anytype, out: *u8) u16 {
    const rc = issue(regs, op_read_status, 1);
    if (rc != 0) return rc;
    out.* = @truncate(regs.read(cdbuf(2)));
    return 0;
}

/// JEDEC 0x9F returns MFR, MEMTYPE, CAPACITY in that byte order.
pub fn readId(regs: anytype, out: *u32) u16 {
    const rc = issue(regs, op_read_id, 3);
    if (rc != 0) return rc;
    const w = regs.read(cdbuf(2));
    out.* = ((w & 0xFF) << 16) | (((w >> 8) & 0xFF) << 8) | ((w >> 16) & 0xFF);
    return 0;
}

// --- tests ---

const std = @import("std");
const cmd = @This();

const Regs = struct {
    mem: [0x200 / 4]u32 = @splat(0),
    done_at: ?u32 = 0,
    reply: u32 = 0,

    pub fn read(self: *Regs, off: usize) u32 {
        return self.mem[off / 4];
    }
    pub fn write(self: *Regs, off: usize, v: u32) void {
        self.mem[off / 4] = v;
        if (off == cmd.off_cdctl0 and v & cmd.cdctl0_trreq != 0) {
            self.mem[cmd.cdbuf(2) / 4] = self.reply;
        }
    }
    pub fn poll(self: *Regs, iter: u32, _: bool) bool {
        const at = self.done_at orelse return false;
        if (iter < at) return false;
        self.mem[cmd.off_ints / 4] = 0x11;
        return true;
    }
};

test "makeCdt packs a 1-byte opcode into CMD's upper byte" {
    try std.testing.expectEqual(@as(u32, 0x0500_0021), cmd.makeCdt(0x05, 1, 0, 1, 0));
    try std.testing.expectEqual(@as(u32, 0x9F00_0061), cmd.makeCdt(0x9F, 1, 0, 3, 0));
    try std.testing.expectEqual(@as(u32, 0x0002_800E), cmd.makeCdt(0x02, 2, 3, 0, 1));
    try std.testing.expectEqual(@as(u32, 0x0000_0003), cmd.makeCdt(0xAA, 3, 0, 0, 0));
}

test "issue writes slot 0, sets TRREQ and clears INTS on completion" {
    var r = Regs{};
    r.mem[cmd.cdbuf(1) / 4] = 7;
    try std.testing.expectEqual(@as(u16, 0), cmd.issue(&r, 0x06, 0));
    try std.testing.expectEqual(cmd.makeCdt(0x06, 1, 0, 0, 0), r.mem[cmd.cdbuf(0) / 4]);
    try std.testing.expectEqual(@as(u32, 0), r.mem[cmd.cdbuf(1) / 4]);
    try std.testing.expectEqual(@as(u32, 1), r.mem[cmd.off_cdctl0 / 4]);
    try std.testing.expectEqual(@as(u32, 0x11), r.mem[cmd.off_intc / 4]);
}

test "a CMDCMP timeout returns 0x203 and leaves INTC alone" {
    var r = Regs{ .done_at = null };
    try std.testing.expectEqual(cmd.hw_timeout, cmd.kick(&r));
    try std.testing.expectEqual(@as(u32, 0), r.mem[cmd.off_intc / 4]);
}

test "readStatus returns CDD0's low byte" {
    var r = Regs{ .reply = 0xABCD_0103, .done_at = 3 };
    var s: u8 = 0;
    try std.testing.expectEqual(@as(u16, 0), cmd.readStatus(&r, &s));
    try std.testing.expectEqual(@as(u8, 0x03), s);
}

test "readId reorders the JEDEC bytes to MFR, TYPE, CAP" {
    var r = Regs{ .reply = 0x001A_609D };
    var id: u32 = 0;
    try std.testing.expectEqual(@as(u16, 0), cmd.readId(&r, &id));
    try std.testing.expectEqual(@as(u32, 0x9D_601A), id);
    var t = Regs{ .done_at = null };
    try std.testing.expectEqual(cmd.hw_timeout, cmd.readId(&t, &id));
}
