//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ETHA error-IRQ status, enable and dispatch (RA8FW-815, was part of
//! ra8_etha.c). Pure: one port's ETHA block comes in as a `regs` value
//! (read32/write32 by offset). Port, block and pointer checks and the
//! callback slots stay in src/etha_irq_abi.zig.

pub const block_count = 3;

pub const off_eams: usize = 0x004;
const off_eatasctm: usize = 0x3B4;
pub const off_eaeis0: usize = 0x500; // block n at +0x10*n
pub const mask_ops: u32 = 0x3;

/// `ra8_etha_status_t`.
pub const Status = extern struct { ops: u8, eaeis0: u32, eaeis1: u32, eaeis2: u32, tas_cycle: u32 };

pub fn blockOk(block: u8) bool {
    return block < block_count;
}

/// EAEISn, EAEIEn, EAEIDn for block n (HUM 32.3.7.1.1-9 p 1659-1668).
fn eis(block: u8) usize {
    return off_eaeis0 + 0x10 * @as(usize, block);
}
pub fn eie(block: u8) usize {
    return eis(block) + 4;
}
pub fn eid(block: u8) usize {
    return eis(block) + 8;
}

/// Mode (EAMS.OPS), the three error status words and the TAS cycle monitor.
pub fn status(regs: anytype) Status {
    return .{
        .ops = @intCast(regs.read32(off_eams) & mask_ops),
        .eaeis0 = regs.read32(eis(0)),
        .eaeis1 = regs.read32(eis(1)),
        .eaeis2 = regs.read32(eis(2)),
        .tas_cycle = regs.read32(off_eatasctm),
    };
}

/// Disables the masked sources, then clears their status bits.
pub fn clear(regs: anytype, block: u8, mask: u32) void {
    regs.write32(eid(block), mask);
    regs.write32(eis(block), regs.read32(eis(block)) & ~mask);
}

pub fn enable(regs: anytype, block: u8, mask: u32) void {
    regs.write32(eie(block), regs.read32(eie(block)) | mask);
}

pub fn disable(regs: anytype, block: u8, mask: u32) void {
    regs.write32(eie(block), regs.read32(eie(block)) & ~mask);
}

/// Snapshots EAEIS0..2, disables what fired, zeroes the status words and
/// returns the snapshot for the callback.
pub fn dispatch(regs: anytype) [block_count]u32 {
    var snap: [block_count]u32 = undefined;
    for (&snap, 0..) |*s, b| s.* = regs.read32(eis(@intCast(b)));
    for (snap, 0..) |s, b| regs.write32(eid(@intCast(b)), s);
    for (0..block_count) |b| regs.write32(eis(@intCast(b)), 0);
    return snap;
}

// --- tests ---

const std = @import("std");
const irq = @This();

/// One port's ETHA block; writes are logged in order.
const Regs = struct {
    mem: [0x180]u32 = @splat(0),
    log: [16][2]u32 = undefined,
    n: usize = 0,
    pub fn read32(self: *Regs, off: usize) u32 {
        return self.mem[off / 4];
    }
    pub fn write32(self: *Regs, off: usize, v: u32) void {
        self.mem[off / 4] = v;
        self.log[self.n] = .{ @intCast(off), v };
        self.n += 1;
    }
};

test "block n maps to EAEISn, EAEIEn, EAEIDn" {
    try std.testing.expectEqual(@as(usize, 0x500), irq.eis(0));
    try std.testing.expectEqual(@as(usize, 0x514), irq.eie(1));
    try std.testing.expectEqual(@as(usize, 0x528), irq.eid(2));
    try std.testing.expect(irq.blockOk(2));
    try std.testing.expect(!irq.blockOk(3));
}

test "status reads OPS, the three status words and the TAS monitor" {
    var r = Regs{};
    r.mem[irq.off_eams / 4] = 0xFFFF_FFFE;
    r.mem[0x500 / 4] = 1;
    r.mem[0x510 / 4] = 2;
    r.mem[0x520 / 4] = 3;
    r.mem[irq.off_eatasctm / 4] = 0x1234;
    const s = irq.status(&r);
    try std.testing.expectEqual(@as(u8, 2), s.ops);
    try std.testing.expectEqual([4]u32{ 1, 2, 3, 0x1234 }, [4]u32{ s.eaeis0, s.eaeis1, s.eaeis2, s.tas_cycle });
}

test "clear disables the mask, then clears only those status bits" {
    var r = Regs{};
    r.mem[0x510 / 4] = 0xFF;
    irq.clear(&r, 1, 0x0F);
    try std.testing.expectEqual([2]u32{ 0x518, 0x0F }, r.log[0]);
    try std.testing.expectEqual(@as(u32, 0xF0), r.mem[0x510 / 4]);
}

test "enable ORs and disable clears only the mask" {
    var r = Regs{};
    r.mem[0x524 / 4] = 0x100;
    irq.enable(&r, 2, 0x3);
    try std.testing.expectEqual(@as(u32, 0x103), r.mem[0x524 / 4]);
    irq.disable(&r, 2, 0x101);
    try std.testing.expectEqual(@as(u32, 0x2), r.mem[0x524 / 4]);
}

test "dispatch snapshots, disables what fired, then zeroes status" {
    var r = Regs{};
    r.mem[0x500 / 4] = 0xA;
    r.mem[0x510 / 4] = 0xB;
    r.mem[0x520 / 4] = 0xC;
    try std.testing.expectEqual([3]u32{ 0xA, 0xB, 0xC }, irq.dispatch(&r));
    const want = [_][2]u32{ .{ 0x508, 0xA }, .{ 0x518, 0xB }, .{ 0x528, 0xC }, .{ 0x500, 0 }, .{ 0x510, 0 }, .{ 0x520, 0 } };
    try std.testing.expectEqual(want.len, r.n);
    for (want, 0..) |w, i| try std.testing.expectEqual(w, r.log[i]);
}
