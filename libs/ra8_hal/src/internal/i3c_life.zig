//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! I3C native bring-up, tear-down and status take (RA8FW-819, was part of
//! ra8_i3c.c). Pure: the I3C block comes in as a `regs` value
//! (read32/write32 by offset); the exports live in src/i3c_life_abi.zig.

const ctl = @import("i3c_ctl.zig");

pub const off_prts: usize = 0x00;
pub const off_rstctl: usize = 0x20;
pub const off_inste: usize = 0x34;
pub const off_inie: usize = 0x38;
pub const off_instfc: usize = 0x3C;

pub const rstctl_ri3crst: u32 = 0x0000_0001;
pub const rstctl_intlrst: u32 = 0x0001_0000;

/// Clocks on, bus off, both software resets pulsed, then every status and
/// enable register zeroed (HUM Ch 40 CECTL/BCTL/RSTCTL). INSTFC is
/// write-only (force), so writing 0 is a clear.
pub fn nativeInit(regs: anytype) void {
    regs.write32(ctl.off_cectl, 1);
    regs.write32(ctl.off_bctl, 0);
    regs.write32(off_rstctl, rstctl_ri3crst);
    regs.write32(off_rstctl, 0);
    regs.write32(off_rstctl, rstctl_intlrst);
    regs.write32(off_rstctl, 0);
    regs.write32(off_prts, 0);
    for ([_]usize{ ctl.off_inst, off_inste, off_inie, off_instfc, ctl.off_msdvad }) |off| regs.write32(off, 0);
}

/// Interrupts and status enables off, then the bus, then the clocks.
pub fn nativeDeinit(regs: anytype) void {
    for ([_]usize{ off_inie, off_inste, ctl.off_bctl, ctl.off_cectl }) |off| regs.write32(off, 0);
}

/// The latched INST flags, cleared in one write.
pub fn takeStatus(regs: anytype) u32 {
    const mask = regs.read32(ctl.off_inst);
    regs.write32(ctl.off_inst, 0);
    return mask;
}

// --- tests ---

const std = @import("std");
const life = @This();

/// The I3C block up to INSTFC; writes are logged in order.
const Regs = struct {
    mem: [16]u32 = @splat(0),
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

fn expectLog(r: *const Regs, want: []const [2]u32) !void {
    try std.testing.expectEqual(want.len, r.n);
    for (want, 0..) |w, i| try std.testing.expectEqual(w, r.log[i]);
}

test "native init pulses both resets, then zeroes status, enables and MSDVAD" {
    var r = Regs{};
    life.nativeInit(&r);
    try expectLog(&r, &.{
        .{ 0x10, 1 },       .{ 0x14, 0 }, .{ 0x20, 1 }, .{ 0x20, 0 },
        .{ 0x20, 0x10000 }, .{ 0x20, 0 }, .{ 0x00, 0 }, .{ 0x30, 0 },
        .{ 0x34, 0 },       .{ 0x38, 0 }, .{ 0x3C, 0 }, .{ 0x18, 0 },
    });
}

test "native deinit clears INIE, INSTE, BCTL then CECTL" {
    var r = Regs{};
    life.nativeDeinit(&r);
    try expectLog(&r, &.{ .{ 0x38, 0 }, .{ 0x34, 0 }, .{ 0x14, 0 }, .{ 0x10, 0 } });
}

test "take status returns INST and clears it" {
    var r = Regs{};
    r.mem[0x30 / 4] = 0x0000_0410;
    try std.testing.expectEqual(@as(u32, 0x410), life.takeStatus(&r));
    try std.testing.expectEqual(@as(u32, 0), r.mem[0x30 / 4]);
    try expectLog(&r, &.{.{ 0x30, 0 }});
}
