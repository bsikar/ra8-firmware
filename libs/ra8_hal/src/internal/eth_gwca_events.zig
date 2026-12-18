//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GWCA status and event dispatch (RA8FW-847, was part of ra8_eth_gwca.c).
//! The handler state and exports live in src/eth_gwca_events_abi.zig.

/// `r_gwca_regs_t` (ra8_ether_regs.h). The C names are inherited from an
/// older layout: +0x00 is really GWMC and +0x04 GWMS. Kept as named.
pub const Regs = extern struct {
    ctrl: u32,
    sts: u32,
    ie: u32,
    iclr: u32,
};

comptime {
    if (@offsetOf(Regs, "iclr") != 0x0C) @compileError("GWCA ICLR must sit at +0x0C");
}

/// `ra8_eth_gwca_event_fn_t`.
pub const EventFn = *const fn (ctx: ?*anyopaque, status_mask: u32) callconv(.c) void;

/// Write `mask` to ICLR, then clear those bits in STS.
pub fn clearStatus(regs: *volatile Regs, mask: u32) void {
    regs.iclr = mask;
    regs.sts = regs.sts & ~mask;
}

/// Snapshot STS, acknowledge all of it, then hand the mask to `f`.
pub fn dispatch(regs: *volatile Regs, f: ?EventFn, ctx: ?*anyopaque) void {
    const mask = regs.sts;
    regs.iclr = mask;
    regs.sts = 0;
    if (f) |g| g(ctx, mask);
}

// --- tests ---

const std = @import("std");
const ev = @This();

var seen_mask: u32 = 0;
var seen_ctx: ?*anyopaque = null;
var calls: u32 = 0;

fn record(ctx: ?*anyopaque, mask: u32) callconv(.c) void {
    seen_ctx = ctx;
    seen_mask = mask;
    calls += 1;
}

test "clearStatus writes ICLR and drops only the masked STS bits" {
    var r = ev.Regs{ .ctrl = 0, .sts = 0b1011, .ie = 0, .iclr = 0 };
    ev.clearStatus(&r, 0b0011);
    try std.testing.expectEqual(@as(u32, 0b0011), r.iclr);
    try std.testing.expectEqual(@as(u32, 0b1000), r.sts);
}

test "dispatch acknowledges the snapshot and hands it to the handler" {
    var r = ev.Regs{ .ctrl = 0, .sts = 0x55, .ie = 0, .iclr = 0 };
    var token: u8 = 7;
    calls = 0;
    ev.dispatch(&r, record, &token);
    try std.testing.expectEqual(@as(u32, 1), calls);
    try std.testing.expectEqual(@as(u32, 0x55), seen_mask);
    try std.testing.expectEqual(@as(?*anyopaque, &token), seen_ctx);
    try std.testing.expectEqual(@as(u32, 0x55), r.iclr);
    try std.testing.expectEqual(@as(u32, 0), r.sts);
}

test "dispatch with no handler still acknowledges" {
    var r = ev.Regs{ .ctrl = 0, .sts = 0x3, .ie = 0, .iclr = 0 };
    calls = 0;
    ev.dispatch(&r, null, null);
    try std.testing.expectEqual(@as(u32, 0), calls);
    try std.testing.expectEqual(@as(u32, 0x3), r.iclr);
    try std.testing.expectEqual(@as(u32, 0), r.sts);
}
