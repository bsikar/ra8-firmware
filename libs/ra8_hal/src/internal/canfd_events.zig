//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CANFD channel status, error-flag clear and event dispatch (RA8FW-860,
//! was part of ra8_canfd.c). Exports live in src/canfd_events.zig.

/// CFDC[0]: NCFG +0x0, CTR +0x4, STS +0x8, ERFL +0xC. HUM Ch 41 p 2766/2772.
pub const Chan = extern struct {
    ncfg: u32 = 0,
    ctr: u32 = 0,
    sts: u32 = 0,
    erfl: u32 = 0,
};

comptime {
    if (@sizeOf(Chan) != 16 or @offsetOf(Chan, "sts") != 8 or @offsetOf(Chan, "erfl") != 12) @compileError("Chan layout");
}

/// `ra8_canfd_event_fn_t`.
pub const EventFn = *const fn (ctx: ?*anyopaque, channel: u8, status_mask: u32) callconv(.c) void;

pub const Handler = struct {
    func: ?EventFn = null,
    ctx: ?*anyopaque = null,
};

pub fn status(chan: *const volatile Chan) u32 {
    return chan.sts;
}

/// ERFL is write-0-to-clear: keep every flag outside `mask`.
pub fn clear(chan: *volatile Chan, mask: u32) void {
    chan.erfl = chan.erfl & ~mask;
}

/// Snapshot ERFL, acknowledge it, then hand the snapshot to the handler.
pub fn dispatch(chan: *volatile Chan, channel: u8, handler: Handler) void {
    const mask = chan.erfl;
    chan.erfl = 0;
    if (handler.func) |f| f(handler.ctx, channel, mask);
}

const std = @import("std");
const ev = @This();

const Seen = struct { channel: u8 = 0xFF, mask: u32 = 0, calls: u32 = 0 };

fn record(ctx: ?*anyopaque, channel: u8, mask: u32) callconv(.c) void {
    const raw = ctx orelse return;
    const seen: *Seen = @ptrCast(@alignCast(raw));
    seen.* = .{ .channel = channel, .mask = mask, .calls = seen.calls + 1 };
}

test "status reads STS and clear keeps flags outside the mask" {
    var c = ev.Chan{ .sts = 0x1234, .erfl = 0b1111 };
    try std.testing.expectEqual(@as(u32, 0x1234), ev.status(&c));
    ev.clear(&c, 0b0101);
    try std.testing.expectEqual(@as(u32, 0b1010), c.erfl);
}

test "dispatch acks ERFL and passes the snapshot to the handler" {
    var c = ev.Chan{ .erfl = 0x80 };
    var seen = Seen{};
    ev.dispatch(&c, 1, .{ .func = record, .ctx = &seen });
    try std.testing.expectEqual(@as(u32, 0), c.erfl);
    try std.testing.expectEqual(Seen{ .channel = 1, .mask = 0x80, .calls = 1 }, seen);
}

test "dispatch without a handler or with null ctx still acks" {
    var c = ev.Chan{ .erfl = 0x3 };
    ev.dispatch(&c, 0, .{});
    try std.testing.expectEqual(@as(u32, 0), c.erfl);
    c.erfl = 0x5;
    ev.dispatch(&c, 0, .{ .func = record, .ctx = null });
    try std.testing.expectEqual(@as(u32, 0), c.erfl);
}
