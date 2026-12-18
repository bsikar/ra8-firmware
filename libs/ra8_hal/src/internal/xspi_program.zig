//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! XSPI flash page program and sector erase (RA8FW-871, was the rest of
//! ra8_xspi_flash.c). Exports live in src/xspi_program_abi.zig. The
//! payload goes into CDD0/CDD1 BEFORE TRREQ, as FSP
//! r_ospi_b_direct_transfer does; kicking first clocks stale CDBUF words
//! onto the bus. HUM Ch 44 p 2986.

const cmd = @import("xspi_cmd.zig");
const rd = @import("xspi_read.zig");

pub const op_write_enable: u8 = 0x06;
pub const op_page_program: u8 = 0x02;
pub const op_erase_sector: u8 = 0x20;
/// `k_ra8_xspi_page_len`: one PP must not cross a NOR page.
pub const page_len: u32 = 256;
/// `k_ra8_flash_program_timeout_us`: RDSR polls before giving up.
const wip_polls: u32 = 32000;
pub const status_wip: u8 = 1 << 0;
pub const timeout: u16 = 0x108;

/// RDSR until WIP clears; a read fault wins over the timeout.
fn pollWipClear(regs: anytype) u16 {
    var i: u32 = 0;
    while (i < wip_polls) : (i += 1) {
        var status: u8 = 0;
        const rc = cmd.readStatus(regs, &status);
        if (rc != 0) return rc;
        if (status & status_wip == 0) return 0;
    }
    return timeout;
}

/// Pack bytes 0..3 into CDD0 and 4..7 into CDD1, little-endian.
pub fn stagePayload(regs: anytype, data: []const u8) void {
    var w: [2]u32 = .{ 0, 0 };
    for (data, 0..) |b, i| w[i / 4] |= @as(u32, b) << @intCast((i % 4) * 8);
    regs.write(cmd.cdbuf(2), w[0]);
    regs.write(cmd.cdbuf(3), w[1]);
}

/// WREN, PP header and payload, then TRREQ and the WIP poll.
fn programChunk(regs: anytype, addr: u32, data: []const u8) u16 {
    const wren = cmd.issue(regs, op_write_enable, 0);
    if (wren != 0) return wren;
    rd.chunkHeader(regs, op_page_program, addr, @intCast(data.len), 1);
    stagePayload(regs, data);
    const rc = cmd.kick(regs);
    if (rc != 0) return rc;
    return pollWipClear(regs);
}

/// Range-check, then program in chunks clamped to 8 bytes and to the page.
pub fn program(regs: anytype, addr: u32, data: []const u8) u16 {
    const rng = rd.rangeCheck(addr, @intCast(data.len));
    if (rng != 0) return rng;
    var off: usize = 0;
    while (off < data.len) {
        const a = addr + @as(u32, @intCast(off));
        const page_left = page_len - (a & (page_len - 1));
        const n = @min(data.len - off, rd.max_chunk, page_left);
        const rc = programChunk(regs, a, data[off .. off + n]);
        if (rc != 0) return rc;
        off += n;
    }
    return 0;
}

/// WREN, 0x20 with no payload, TRREQ, then the WIP poll.
pub fn eraseSector(regs: anytype, addr: u32) u16 {
    const rng = rd.rangeCheck(addr, 0);
    if (rng != 0) return rng;
    const wren = cmd.issue(regs, op_write_enable, 0);
    if (wren != 0) return wren;
    rd.chunkHeader(regs, op_erase_sector, addr, 0, 1);
    const rc = cmd.kick(regs);
    if (rc != 0) return rc;
    return pollWipClear(regs);
}

// --- tests ---

const std = @import("std");
const pg = @This();

const off_cdctl0 = 0x070;
const off_ints = 0x190;

/// NOR model: logs each kick's CDT opcode, CDA and CDD0/CDD1 as seen AT
/// the kick; RDSR reports WIP for `busy` polls. `fail_on` times out a kick.
const Regs = struct {
    mem: [0x200 / 4]u32 = @splat(0),
    kicks: u32 = 0,
    fail_on: ?u32 = null,
    busy: u32 = 0,
    ops: [16]u8 = @splat(0),
    addrs: [16]u32 = @splat(0),
    lo: [16]u32 = @splat(0),
    sizes: [16]u32 = @splat(0),
    hi: [16]u32 = @splat(0),

    pub fn read(self: *Regs, off: usize) u32 {
        return self.mem[off / 4];
    }
    pub fn write(self: *Regs, off: usize, v: u32) void {
        self.mem[off / 4] = v;
        if (off != off_cdctl0 or v & 1 == 0) return;
        const op: u8 = @truncate(self.mem[0x80 / 4] >> 24);
        if (op != 0x05 and self.kicks < self.ops.len) {
            const k = self.kicks;
            self.ops[k] = op;
            self.addrs[k] = self.mem[0x84 / 4];
            self.lo[k] = self.mem[0x88 / 4];
            self.hi[k] = self.mem[0x8C / 4];
            self.sizes[k] = (self.mem[0x80 / 4] >> 5) & 0xF;
        }
        self.kicks += 1;
        if (op == 0x05) {
            self.mem[0x88 / 4] = if (self.busy > 0) 1 else 0;
            if (self.busy > 0) self.busy -= 1;
        }
    }
    pub fn poll(self: *Regs, _: u32, _: bool) bool {
        if (self.fail_on) |k| if (self.kicks == k) return false;
        self.mem[off_ints / 4] = 1;
        return true;
    }
};

test "programChunk stages the payload before TRREQ" {
    var r = Regs{};
    try std.testing.expectEqual(@as(u16, 0), pg.programChunk(&r, 0x100, &.{ 1, 2, 3, 4, 5 }));
    try std.testing.expectEqual(@as(u8, 0x06), r.ops[0]);
    try std.testing.expectEqual(@as(u8, 0x02), r.ops[1]);
    try std.testing.expectEqual(@as(u32, 0x100), r.addrs[1]);
    try std.testing.expectEqual(@as(u32, 0x0403_0201), r.lo[1]);
    try std.testing.expectEqual(@as(u32, 5), r.hi[1]);
}

test "program splits at the 256-byte page and the 8-byte slot" {
    var r = Regs{};
    const data: [12]u8 = @splat(0xAA);
    try std.testing.expectEqual(@as(u16, 0), pg.program(&r, 0xFC, &data));
    // WREN, PP, RDSR per chunk; chunks at 0xFC (4 bytes), 0x100 (8 bytes).
    try std.testing.expectEqual(@as(u32, 6), r.kicks);
    try std.testing.expectEqual(@as(u32, 0xFC), r.addrs[1]);
    try std.testing.expectEqual(@as(u32, 4), r.sizes[1]);
    try std.testing.expectEqual(@as(u32, 0x100), r.addrs[4]);
    try std.testing.expectEqual(@as(u32, 8), r.sizes[4]);
}

test "pollWipClear waits out WIP and times out when it stays set" {
    var r = Regs{ .busy = 3 };
    try std.testing.expectEqual(@as(u16, 0), pg.pollWipClear(&r));
    try std.testing.expectEqual(@as(u32, 4), r.kicks);
    r.busy = pg.wip_polls;
    try std.testing.expectEqual(pg.timeout, pg.pollWipClear(&r));
}

test "eraseSector sends WREN then 0x20 with no data" {
    var r = Regs{};
    try std.testing.expectEqual(@as(u16, 0), pg.eraseSector(&r, 0x1000));
    try std.testing.expectEqual(@as(u8, 0x20), r.ops[1]);
    try std.testing.expectEqual(@as(u32, 0x1000), r.addrs[1]);
    try std.testing.expectEqual(@as(u32, 0), r.sizes[1]);
}

test "a WREN timeout or an out-of-range address stops early" {
    var r = Regs{ .fail_on = 1 };
    try std.testing.expectEqual(@as(u16, 0x203), pg.eraseSector(&r, 0));
    try std.testing.expectEqual(@as(u32, 1), r.kicks);
    var q = Regs{};
    try std.testing.expectEqual(@as(u16, 0x103), pg.program(&q, 0xFF_FFFF, &.{ 1, 2 }));
    try std.testing.expectEqual(@as(u32, 0), q.kicks);
}
