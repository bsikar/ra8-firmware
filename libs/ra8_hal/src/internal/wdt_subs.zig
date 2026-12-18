//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! WDT event subscriber table (RA8FW-890, was part of ra8_wdt.c). Slot 0
//! belongs to the legacy attach API; subscribe hands out slots 1..5.
//! Exports live in src/wdt_subs_abi.zig.

const max_subs: u8 = 6;
pub const legacy_slot: u8 = 0;

pub const EventFn = *const fn (ctx: ?*anyopaque, status_mask: u16) callconv(.c) void;

pub const Slot = struct {
    func: ?EventFn = null,
    ctx: ?*anyopaque = null,
};

pub const Error = error{ Full, BadSlot, Empty };

pub const Table = struct {
    slots: [max_subs]Slot = @splat(.{}),

    /// A null func clears the legacy slot.
    pub fn attach(self: *Table, func: ?EventFn, ctx: ?*anyopaque) void {
        self.slots[legacy_slot] = .{ .func = func, .ctx = ctx };
    }

    pub fn subscribe(self: *Table, func: EventFn, ctx: ?*anyopaque) Error!u8 {
        var i: u8 = legacy_slot + 1;
        while (i < max_subs) : (i += 1) {
            if (self.slots[i].func == null) {
                self.slots[i] = .{ .func = func, .ctx = ctx };
                return i;
            }
        }
        return error.Full;
    }

    pub fn unsubscribe(self: *Table, slot: u8) Error!void {
        if (slot >= max_subs) return error.BadSlot;
        if (self.slots[slot].func == null) return error.Empty;
        self.slots[slot] = .{};
    }

    pub fn count(self: *const Table) u8 {
        var n: u8 = 0;
        for (self.slots) |s| {
            if (s.func != null) n += 1;
        }
        return n;
    }

    pub fn clear(self: *Table) void {
        self.slots = @splat(.{});
    }

    /// Calls every registered slot in index order with the latched mask.
    pub fn notify(self: *const Table, mask: u16) void {
        for (self.slots) |s| {
            if (s.func) |f| f(s.ctx, mask);
        }
    }
};

// --- tests ---

const std = @import("std");
const subs = @This();

var hits: [8]u16 = undefined;
var hit_count: usize = 0;

fn record(ctx: ?*anyopaque, mask: u16) callconv(.c) void {
    const tagged: u16 = if (ctx) |c| @as(*u16, @ptrCast(@alignCast(c))).* else 0;
    hits[hit_count] = tagged | mask;
    hit_count += 1;
}

test "subscribe skips the legacy slot and fills 1..5" {
    var t: subs.Table = .{};
    for (1..subs.max_subs) |want| try std.testing.expectEqual(@as(u8, @intCast(want)), try t.subscribe(record, null));
    try std.testing.expectError(error.Full, t.subscribe(record, null));
    try std.testing.expectEqual(@as(u8, 5), t.count());
}

test "attach owns slot 0 and null clears it" {
    var t: subs.Table = .{};
    t.attach(record, null);
    try std.testing.expectEqual(@as(u8, 1), t.count());
    try std.testing.expectEqual(@as(u8, 1), try t.subscribe(record, null));
    t.attach(null, null);
    try std.testing.expectEqual(@as(u8, 1), t.count());
}

test "unsubscribe rejects bad and empty slots" {
    var t: subs.Table = .{};
    try std.testing.expectError(error.BadSlot, t.unsubscribe(6));
    try std.testing.expectError(error.Empty, t.unsubscribe(2));
    const s = try t.subscribe(record, null);
    try t.unsubscribe(s);
    try std.testing.expectEqual(@as(u8, 0), t.count());
}

test "notify calls slots in order with their context, clear empties" {
    var t: subs.Table = .{};
    var a: u16 = 1;
    var b: u16 = 2;
    _ = try t.subscribe(record, &b);
    t.attach(record, &a);
    hit_count = 0;
    t.notify(0x4000);
    try std.testing.expectEqual(@as(usize, 2), hit_count);
    try std.testing.expectEqual(@as(u16, 0x4001), hits[0]);
    try std.testing.expectEqual(@as(u16, 0x4002), hits[1]);
    t.clear();
    try std.testing.expectEqual(@as(u8, 0), t.count());
}
