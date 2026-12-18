//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! ETHA lifecycle and mode control (RA8FW-817, the last of ra8_etha.c).
//! Pure: one port's ETHA block comes in as a `regs` value (read32/write32 by
//! offset). The EAMS poll, MSTP gate, slots and checks live in
//! src/etha_life_abi.zig.

const irq = @import("etha_irq.zig");

pub const off_eamc: usize = 0x00;
pub const off_eams: usize = 0x04;
pub const mask_opc: u32 = 0x3;
pub const mask_ops: u32 = 0x3;

pub const opc_reset: u32 = 0;
pub const opc_disable: u32 = 1;
pub const opc_config: u32 = 2;
pub const opc_operation: u32 = 3;

/// `ra8_etha_config_t`.
pub const Config = extern struct { initial_mode: u8, eaeie0_mask: u32, eaeie1_mask: u32, eaeie2_mask: u32 };

/// Initial mode, then every error source disabled, then the cfg enables
/// (HUM 32.3.1.1 p 1630, 32.3.7.1.2-9 p 1661-1668).
pub fn init(regs: anytype, cfg: *const Config) void {
    regs.write32(off_eamc, cfg.initial_mode & mask_opc);
    for (0..irq.block_count) |b| regs.write32(irq.eid(@intCast(b)), 0xFFFF_FFFF);
    const masks = [_]u32{ cfg.eaeie0_mask, cfg.eaeie1_mask, cfg.eaeie2_mask };
    for (masks, 0..) |m, b| regs.write32(irq.eie(@intCast(b)), m);
}

/// RESET, then every error enable cleared. The MSTP gate stays on: the rest
/// of the Ethernet subsystem shares it and ra8_eth_deinit drops it.
pub fn deinit(regs: anytype) void {
    regs.write32(off_eamc, opc_reset);
    for (0..irq.block_count) |b| regs.write32(irq.eie(@intCast(b)), 0);
}

pub fn reset(regs: anytype) void {
    regs.write32(off_eamc, opc_reset);
    regs.write32(off_eamc, opc_config);
}

/// Only CONFIG and DISABLE are polled for: MRMAC writes need the port in
/// CONFIG, and OPERATION -> DISABLE must land before the next CONFIG. RESET
/// and OPERATION are fire-and-forget (EAMS never leaves CONFIG on an unwired
/// port, so polling there would hang the bench loopback test).
pub fn waits(mode: u8) bool {
    return mode == opc_config or mode == opc_disable;
}

// --- tests ---

const std = @import("std");
const life = @This();

/// One port's ETHA block; writes are logged in order.
const Regs = struct {
    mem: [0x180]u32 = @splat(0),
    log: [8][2]u32 = undefined,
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

test "init sets the mode, disables every source, then writes the enables" {
    var r = Regs{};
    const cfg = life.Config{ .initial_mode = 0xFE, .eaeie0_mask = 1, .eaeie1_mask = 2, .eaeie2_mask = 3 };
    life.init(&r, &cfg);
    try expectLog(&r, &.{
        .{ 0x000, 2 },
        .{ 0x508, 0xFFFF_FFFF },
        .{ 0x518, 0xFFFF_FFFF },
        .{ 0x528, 0xFFFF_FFFF },
        .{ 0x504, 1 },
        .{ 0x514, 2 },
        .{ 0x524, 3 },
    });
}

test "deinit enters RESET and clears every enable" {
    var r = Regs{};
    life.deinit(&r);
    try expectLog(&r, &.{ .{ 0x000, 0 }, .{ 0x504, 0 }, .{ 0x514, 0 }, .{ 0x524, 0 } });
}

test "reset passes through RESET into CONFIG" {
    var r = Regs{};
    life.reset(&r);
    try expectLog(&r, &.{ .{ 0x000, 0 }, .{ 0x000, 2 } });
}

test "only CONFIG and DISABLE wait for EAMS" {
    try std.testing.expect(!life.waits(0));
    try std.testing.expect(life.waits(1));
    try std.testing.expect(life.waits(2));
    try std.testing.expect(!life.waits(3));
}
