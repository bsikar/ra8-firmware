//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GWCA init, deinit and enter_stop (RA8FW-851, the last of ra8_eth_gwca.c).
//! Exports live in src/eth_gwca_life_abi.zig. `ops` supplies mstpEnable,
//! mstpDisable, fail(msg, err), info(msg) and clearHandler.

pub const events = @import("eth_gwca_events.zig");

pub const ok: u16 = 0;

/// FWPCn.DDE, bit 0: extended descriptor format for that agent. Without it
/// the AXI init handshake (GWARIRM.ARR) never asserts.
pub const fwpc_dde: u32 = 0x1;

/// GWCA's four control words plus the three MFWD agent FWPC registers.
pub const View = struct {
    gwca: *volatile events.Regs,
    fwpc: [3]*volatile u32,
};

/// Power the block, clear GWCA control/status, then turn on DDE per agent.
///
/// If GWCA was in OPERATION mode (e.g. from a prior run across warm reset),
/// it transitions through DISABLE mode first per HUM Ch 34.3.1.1 "GWMC" p 1792
/// to allow pending AXI bus activity to cleanly drain before entering RESET.
pub fn init(ops: anytype, v: View) u16 {
    const err = ops.mstpEnable();
    if (err != ok) {
        ops.fail("gwca_init: mstp enable", err);
        return err;
    }
    if ((v.gwca.ctrl & 0x3) != 0) {
        v.gwca.ctrl = (v.gwca.ctrl & ~@as(u32, 0x3)) | 1;
    }
    v.gwca.ctrl = 0;
    v.gwca.sts = 0;
    v.gwca.ie = 0;
    v.gwca.iclr = 0;
    for (v.fwpc) |r| r.* = (r.* & ~fwpc_dde) | fwpc_dde;
    ops.info("gwca_init");
    return ok;
}

/// Stop the block, drop the handler, then gate its clock.
pub fn deinit(ops: anytype, v: View) u16 {
    if ((v.gwca.ctrl & 0x3) != 0) {
        v.gwca.ctrl = (v.gwca.ctrl & ~@as(u32, 0x3)) | 1;
    }
    v.gwca.ctrl = 0;
    v.gwca.ie = 0;
    ops.clearHandler();
    return ops.mstpDisable();
}

/// Stop the block and gate its clock; the handler stays attached.
pub fn enterStop(ops: anytype, v: View) u16 {
    if ((v.gwca.ctrl & 0x3) != 0) {
        v.gwca.ctrl = (v.gwca.ctrl & ~@as(u32, 0x3)) | 1;
    }
    v.gwca.ctrl = 0;
    return ops.mstpDisable();
}

// --- tests ---

const std = @import("std");
const life = @This();

/// Appends one letter per call so the tests can pin the order.
const Ops = struct {
    log: *std.ArrayList(u8),
    enable_err: u16 = 0,
    pub fn mstpEnable(self: Ops) u16 {
        self.log.append(std.testing.allocator, 'E') catch unreachable;
        return self.enable_err;
    }
    pub fn mstpDisable(self: Ops) u16 {
        self.log.append(std.testing.allocator, 'D') catch unreachable;
        return 0;
    }
    pub fn fail(self: Ops, _: [*:0]const u8, _: u16) void {
        self.log.append(std.testing.allocator, 'F') catch unreachable;
    }
    pub fn info(self: Ops, _: [*:0]const u8) void {
        self.log.append(std.testing.allocator, 'I') catch unreachable;
    }
    pub fn clearHandler(self: Ops) void {
        self.log.append(std.testing.allocator, 'C') catch unreachable;
    }
};

test "init clears GWCA, sets DDE on every agent and logs once" {
    var log: std.ArrayList(u8) = .empty;
    defer log.deinit(std.testing.allocator);
    var g: life.events.Regs = .{ .ctrl = 5, .sts = 6, .ie = 7, .iclr = 8 };
    var f = [3]u32{ 0x10, 0x11, 0xFFFF_FFFE };
    const v = life.View{ .gwca = &g, .fwpc = .{ &f[0], &f[1], &f[2] } };
    try std.testing.expectEqual(life.ok, life.init(Ops{ .log = &log }, v));
    try std.testing.expectEqualStrings("EI", log.items);
    try std.testing.expectEqual(@as(u32, 0), g.ctrl | g.sts | g.ie | g.iclr);
    try std.testing.expectEqualSlices(u32, &.{ 0x11, 0x11, 0xFFFF_FFFF }, &f);
}

test "init transitions through DISABLE before RESET when GWCA starts in OPERATION" {
    var log: std.ArrayList(u8) = .empty;
    defer log.deinit(std.testing.allocator);
    var g: life.events.Regs = .{ .ctrl = 3, .sts = 3, .ie = 0, .iclr = 0 };
    var f = [3]u32{ 0, 0, 0 };
    const v = life.View{ .gwca = &g, .fwpc = .{ &f[0], &f[1], &f[2] } };
    try std.testing.expectEqual(life.ok, life.init(Ops{ .log = &log }, v));
    try std.testing.expectEqualStrings("EI", log.items);
    try std.testing.expectEqual(@as(u32, 0), g.ctrl | g.sts | g.ie | g.iclr);
}

test "init stops before touching registers when MSTP fails" {
    var log: std.ArrayList(u8) = .empty;
    defer log.deinit(std.testing.allocator);
    var g: life.events.Regs = .{ .ctrl = 5, .sts = 6, .ie = 7, .iclr = 8 };
    var f = [3]u32{ 0, 0, 0 };
    const v = life.View{ .gwca = &g, .fwpc = .{ &f[0], &f[1], &f[2] } };
    try std.testing.expectEqual(@as(u16, 0x205), life.init(Ops{ .log = &log, .enable_err = 0x205 }, v));
    try std.testing.expectEqualStrings("EF", log.items);
    try std.testing.expectEqual(@as(u32, 5), g.ctrl);
    try std.testing.expectEqual(@as(u32, 0), f[0]);
}

test "deinit drops the handler before gating; enter_stop keeps it" {
    var log: std.ArrayList(u8) = .empty;
    defer log.deinit(std.testing.allocator);
    var g: life.events.Regs = .{ .ctrl = 3, .sts = 1, .ie = 9, .iclr = 0 };
    var f = [3]u32{ 0, 0, 0 };
    const v = life.View{ .gwca = &g, .fwpc = .{ &f[0], &f[1], &f[2] } };
    try std.testing.expectEqual(life.ok, life.deinit(Ops{ .log = &log }, v));
    try std.testing.expectEqualStrings("CD", log.items);
    try std.testing.expectEqual(@as(u32, 0), g.ctrl | g.ie);
    try std.testing.expectEqual(@as(u32, 1), g.sts);
    log.clearRetainingCapacity();
    g.ctrl = 3;
    try std.testing.expectEqual(life.ok, life.enterStop(Ops{ .log = &log }, v));
    try std.testing.expectEqualStrings("D", log.items);
    try std.testing.expectEqual(@as(u32, 0), g.ctrl);
}
