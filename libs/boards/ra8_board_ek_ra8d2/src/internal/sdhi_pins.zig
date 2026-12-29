//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! The SDHI1_B bus pins. The EK-RA8D2 v1 has no on-board micro-SD socket, so
//! these are for an adapter on the headers.

const hal = @import("hal.zig");
pub const hooks = @import("hooks.zig");
pub const BoardHooks = hooks.BoardHooks;
pub const setHooks = hooks.set;
pub const resetHooks = hooks.reset;
const vocab = @import("vocab.zig");

const Err = vocab.Err;
const Pin = vocab.Pin;
const Psel = vocab.Psel;

/// CLK, CMD, DAT0..DAT3: P400 through P405, in bus order (RA8D2 datasheet
/// Table 1.16: the port-4 bus is SDHI1_B). The mechanical card-detect pad
/// (P406) and the GPIO SD_READY pad (P407) are NOT peripheral routes; the
/// consumer owns them as GPIOs.
pub const bus = [_]u16{
    Pin.pack(4, 0),
    Pin.pack(4, 1),
    Pin.pack(4, 2),
    Pin.pack(4, 3),
    Pin.pack(4, 4),
    Pin.pack(4, 5),
};

pub fn init() u16 {
    for (bus) |pin| {
        const err = hal.ra8_pfs_route_peripheral(pin, Psel.sdhi, "ra8_board.sdhi");
        if (err != Err.ok) return err;
    }
    return Err.ok;
}

test "six peripheral pins, P400 through P405 in bus order" {
    try std.testing.expectEqual(@as(usize, 6), sdhi_pins.bus.len);
    for (sdhi_pins.bus, 0..) |pin, i| {
        try std.testing.expectEqual(@as(u16, @intCast(0x0400 + i)), pin);
    }
}

const std = @import("std");
const sdhi_pins = @This();

var routed: [16]u16 = undefined;
var routed_psel: [16]u32 = undefined;
var routed_owner: []const u8 = "";
var routed_count: usize = 0;
var fail_at: usize = 0xFF;

fn mockPfsRoute(pin: u16, psel: u8, owner: [*:0]const u8) u16 {
    if (routed_count < routed.len) {
        routed[routed_count] = pin;
        routed_psel[routed_count] = psel;
    }
    routed_owner = std.mem.span(owner);
    routed_count += 1;
    return if (routed_count - 1 == fail_at) 0x307 else 0;
}

fn reset() void {
    sdhi_pins.setHooks(.{
        .pfs_route_peripheral = &mockPfsRoute,
    });
    routed_count = 0;
    fail_at = 0xFF;
}

test "init routes all six to the SDHI function" {
    reset();
    try std.testing.expectEqual(@as(u32, 0), sdhi_pins.init());
    try std.testing.expectEqual(@as(usize, 6), routed_count);
    for (0..6) |i| {
        try std.testing.expectEqual(sdhi_pins.bus[i], routed[i]);
        try std.testing.expectEqual(@as(u32, 0x15), routed_psel[i]);
    }
}

test "the route is claimed under the board's own owner tag" {
    reset();
    _ = sdhi_pins.init();
    try std.testing.expectEqualStrings("ra8_board.sdhi", routed_owner);
}

test "a routing failure stops at the failing pin" {
    reset();
    fail_at = 2;
    try std.testing.expectEqual(@as(u32, 0x307), sdhi_pins.init());
    try std.testing.expectEqual(@as(usize, 3), routed_count);
}
