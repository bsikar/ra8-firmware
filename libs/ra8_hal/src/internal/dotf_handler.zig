//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! DOTF event dispatch (RA8FW-834, was part of ra8_dotf.c). The handler state and
//! exports live in src/dotf_handler.zig.

const power = @import("dotf_power.zig");

/// `ra8_dotf_event_fn_t`.
pub const EventFn = *const fn (ctx: ?*anyopaque, channel: u8) callconv(.c) void;

/// Call `f(ctx, channel)` unless the channel is out of range or `f` is null.
pub fn dispatch(f: ?EventFn, ctx: ?*anyopaque, channel: u8) void {
    if (!power.channelInRange(channel)) return;
    if (f) |g| g(ctx, channel);
}

const std = @import("std");
const test_sut = @This();

const Seen = struct { calls: u32 = 0, channel: u8 = 0xFF };

fn record(ctx: ?*anyopaque, channel: u8) callconv(.c) void {
    const raw = ctx orelse return;
    const s: *Seen = @ptrCast(@alignCast(raw));
    s.calls += 1;
    s.channel = channel;
}

test "dispatch calls the handler with its context and channel" {
    var s = Seen{};
    test_sut.dispatch(record, &s, 1);
    try std.testing.expectEqual(@as(u32, 1), s.calls);
    try std.testing.expectEqual(@as(u8, 1), s.channel);
}

test "dispatch ignores an out-of-range channel" {
    var s = Seen{};
    test_sut.dispatch(record, &s, 2);
    try std.testing.expectEqual(@as(u32, 0), s.calls);
}

test "dispatch with no handler or null ctx does not trap" {
    test_sut.dispatch(null, null, 0);
    test_sut.dispatch(record, null, 0);
}
