//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! XSPI flash read path (RA8FW-870, was part of ra8_xspi_flash): the
//! 3-byte address bound, the per-chunk CDT/CDA header and the JEDEC 0x03
//! read. Exports live in src/xspi_read.zig. HUM Ch 44 p 2986.

const cmd = @import("xspi_cmd.zig");

/// 2^24: ADDSIZE = 3 cannot carry a larger address.
const addr_space_3byte: u32 = 0x100_0000;
/// CDD0 + CDD1 carry 8 data bytes per manual command.
pub const max_chunk: u32 = 8;
/// Maximum bytes per xSPI read/program call.
pub const max_xfer: u32 = 4096;
pub const op_read: u8 = 0x03;
pub const invalid_arg: u16 = 0x103;

/// Reject a [addr, addr + len) window the 3-byte address phase can't reach.
pub fn rangeCheck(addr: u32, len: u32) u16 {
    if (addr >= addr_space_3byte) return invalid_arg;
    if (len > addr_space_3byte - addr) return invalid_arg;
    return 0;
}

/// CDT (1-byte opcode, 3-byte address, `n` data bytes) and CDA for slot 0.
pub fn chunkHeader(regs: anytype, opcode: u8, addr: u32, n: u8, is_write: u8) void {
    regs.write(cmd.cdbuf(0), cmd.makeCdt(opcode, 1, 3, n, is_write));
    regs.write(cmd.cdbuf(1), addr);
}

/// One 0x03 read of out.len (1..8) bytes; CDD0 holds bytes 0..3, CDD1 4..7.
pub fn readChunk(regs: anytype, addr: u32, out: []u8) u16 {
    chunkHeader(regs, op_read, addr, @intCast(out.len), 0);
    const rc = cmd.kick(regs);
    if (rc != 0) return rc;
    if (out.len == 0) return 0;
    const w0 = regs.read(cmd.cdbuf(2));
    const w1 = if (out.len > 4) regs.read(cmd.cdbuf(3)) else 0;
    for (out, 0..) |*b, i| {
        const word = if (i < 4) w0 else w1;
        b.* = @truncate(word >> @intCast((i % 4) * 8));
    }
    return 0;
}

/// Range-check, then walk `buf` in 8-byte chunks; the first error wins.
pub fn read(regs: anytype, addr: u32, buf: []u8) u16 {
    const rng = rangeCheck(addr, @intCast(buf.len));
    if (rng != 0) return rng;
    var off: usize = 0;
    while (off < buf.len) {
        const n = @min(buf.len - off, max_chunk);
        const rc = readChunk(regs, addr + @as(u32, @intCast(off)), buf[off .. off + n]);
        if (rc != 0) return rc;
        off += n;
    }
    return 0;
}

const std = @import("std");
const rd = @This();

const off_cdctl0 = 0x070;
const off_ints = 0x190;

/// Flash model: each TRREQ serves CDA's bytes (value = addr & 0xFF) into
/// CDD0/CDD1 and logs the CDT. `fail_on` makes that kick time out.
const Regs = struct {
    mem: [0x200 / 4]u32 = @splat(0),
    kicks: u32 = 0,
    cdd_reads: u32 = 0,
    fail_on: ?u32 = null,
    cdts: [8]u32 = @splat(0),

    pub fn read(self: *Regs, off: usize) u32 {
        if (off == 0x88 or off == 0x8C) self.cdd_reads += 1;
        return self.mem[off / 4];
    }
    pub fn write(self: *Regs, off: usize, v: u32) void {
        self.mem[off / 4] = v;
        if (off != off_cdctl0 or v & 1 == 0) return;
        if (self.kicks < self.cdts.len) self.cdts[self.kicks] = self.mem[0x80 / 4];
        self.kicks += 1;
        const a = self.mem[0x84 / 4];
        var w: [2]u32 = .{ 0, 0 };
        for (0..8) |i| w[i / 4] |= ((a + @as(u32, @intCast(i))) & 0xFF) << @intCast((i % 4) * 8);
        self.mem[0x88 / 4] = w[0];
        self.mem[0x8C / 4] = w[1];
    }
    pub fn poll(self: *Regs, _: u32, _: bool) bool {
        if (self.fail_on) |k| if (self.kicks == k) return false;
        self.mem[off_ints / 4] = 1;
        return true;
    }
};

test "rangeCheck bounds the window to 2^24" {
    try std.testing.expectEqual(@as(u16, 0), rd.rangeCheck(0, rd.addr_space_3byte));
    try std.testing.expectEqual(@as(u16, 0), rd.rangeCheck(0xFF_FFFF, 1));
    try std.testing.expectEqual(rd.invalid_arg, rd.rangeCheck(0xFF_FFFF, 2));
    try std.testing.expectEqual(rd.invalid_arg, rd.rangeCheck(rd.addr_space_3byte, 0));
}

test "chunkHeader writes a 3-byte-address CDT and CDA" {
    var r = Regs{};
    rd.chunkHeader(&r, 0x02, 0x1234, 8, 1);
    try std.testing.expectEqual(@as(u32, 0x0200_810D), r.mem[0x80 / 4]);
    try std.testing.expectEqual(@as(u32, 0x1234), r.mem[0x84 / 4]);
}

test "read walks 13 bytes as an 8-byte and a 5-byte chunk" {
    var r = Regs{};
    var buf: [13]u8 = undefined;
    try std.testing.expectEqual(@as(u16, 0), rd.read(&r, 0x40, &buf));
    try std.testing.expectEqual(@as(u32, 2), r.kicks);
    for (buf, 0..) |b, i| try std.testing.expectEqual(@as(u8, @intCast(0x40 + i)), b);
    try std.testing.expectEqual(@as(u32, 0x0300_010D), r.cdts[0]);
    try std.testing.expectEqual(@as(u32, 0x0300_00AD), r.cdts[1]);
    try std.testing.expectEqual(@as(u32, 4), r.cdd_reads);
    r.cdd_reads = 0;
    try std.testing.expectEqual(@as(u16, 0), rd.read(&r, 0x50, buf[0..4]));
    for (buf[0..4], 0..) |b, i| try std.testing.expectEqual(@as(u8, @intCast(0x50 + i)), b);
    try std.testing.expectEqual(@as(u32, 1), r.cdd_reads);
}

test "a timeout on the second chunk stops the walk" {
    var r = Regs{ .fail_on = 2 };
    var buf: [16]u8 = @splat(0);
    try std.testing.expectEqual(@as(u16, 0x203), rd.read(&r, 0, &buf));
    try std.testing.expectEqual(@as(u32, 2), r.kicks);
    try std.testing.expectEqual(@as(u8, 0), buf[8]);
}

test "an out-of-range window issues no command" {
    var r = Regs{};
    var buf: [4]u8 = undefined;
    try std.testing.expectEqual(rd.invalid_arg, rd.read(&r, 0xFF_FFFE, &buf));
    try std.testing.expectEqual(@as(u32, 0), r.kicks);
}
