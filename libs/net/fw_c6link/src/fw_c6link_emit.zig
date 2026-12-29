//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! C ABI for the event fan-out: `emitAbi`, which every decoded
//! announcement from the co-processor passes through on its way to the
//! application's event callback.

const header = @import("c6link_api.zig");

/// The public `fw_c6link` type view, re-exported for the host test.
const c = header.c;

/// `emitAbi`: record and deliver one announcement.
///
/// A boot announcement marks the handle as having seen the co-processor
/// start, the running pump (if any) counts it, then the callback (if any)
/// receives it.
/// Record and deliver one announcement directly without crossing the C ABI.
pub fn emit(link: *c.Link, event: *const c.Event) void {
    if (event.kind == c.ra8_c6link_event_boot) link.boot_seen = true;
    if (link.stats) |stats| stats.*.events +%= 1;
    if (link.event_cb) |deliver| deliver(link.cb_ctx, event);
}

pub fn emitAbi(link: ?*c.Link, ev: ?*const c.Event) void {
    const handle = link orelse return;
    const event = ev orelse return;
    emit(handle, event);
}

test {
    @import("std").testing.refAllDecls(abi_tests);
}

const abi_self = @This();

const abi_tests = struct {
    const std = @import("std");
    const emit_abi = abi_self;

    const Seen = struct {
        calls: usize = 0,
        ctx: ?*anyopaque = null,
        kind: u32 = 0xFFFF,
    };

    var seen: Seen = .{};

    fn onEvent(ctx: ?*anyopaque, ev: ?*const c.Event) void {
        seen.calls += 1;
        seen.ctx = ctx;
        seen.kind = @intCast(ev.?.kind);
    }

    fn event(kind: anytype) c.Event {
        var ev: c.Event = .{};
        ev.kind = @intCast(kind);
        return ev;
    }

    test "a boot announcement marks the handle, counts and reaches the callback" {
        seen = .{};
        var link: c.Link = .{};
        var stats: c.Stats = .{};
        var marker: u8 = 0;
        link.event_cb = onEvent;
        link.cb_ctx = &marker;
        link.stats = &stats;
        const ev = event(c.ra8_c6link_event_boot);
        emit_abi.emitAbi(&link, &ev);
        try std.testing.expect(link.boot_seen);
        try std.testing.expectEqual(@as(u16, 1), stats.events);
        try std.testing.expectEqual(@as(usize, 1), seen.calls);
        try std.testing.expectEqual(@as(?*anyopaque, &marker), seen.ctx);
        try std.testing.expectEqual(@as(u32, c.ra8_c6link_event_boot), seen.kind);
    }

    test "another announcement leaves the boot flag alone" {
        seen = .{};
        var link: c.Link = .{};
        link.event_cb = onEvent;
        const ev = event(c.ra8_c6link_event_boot + 1);
        emit_abi.emitAbi(&link, &ev);
        try std.testing.expect(!link.boot_seen);
        try std.testing.expectEqual(@as(usize, 1), seen.calls);
    }

    test "no callback, no pump, or a null argument is quiet" {
        seen = .{};
        var link: c.Link = .{};
        const ev = event(c.ra8_c6link_event_boot);
        emit_abi.emitAbi(&link, &ev);
        try std.testing.expect(link.boot_seen);

        link.boot_seen = false;
        link.event_cb = onEvent;
        emit_abi.emitAbi(null, &ev);
        emit_abi.emitAbi(&link, null);
        try std.testing.expect(!link.boot_seen);
        try std.testing.expectEqual(@as(usize, 0), seen.calls);
    }
};
