//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Which package pins carry the SPH0690 microphone clock and data.

const hal = @import("hal.zig");
pub const hooks = @import("hooks.zig");
pub const BoardHooks = hooks.BoardHooks;
pub const setHooks = hooks.set;
pub const resetHooks = hooks.reset;
const vocab = @import("vocab.zig");

const Err = vocab.Err;
const Pin = vocab.Pin;

/// A routed PDM pin and the owner string the PFS arbiter records, so a
/// double-claim names the board function rather than a bare pin number.
pub const Route = struct {
    pin: u16,
    owner: [:0]const u8,
};

pub const clk: u16 = Pin.pack(8, 12);
pub const dat: u16 = Pin.pack(5, 2);

pub const routes = [_]Route{
    .{ .pin = clk, .owner = "board.pdm.clk" },
    .{ .pin = dat, .owner = "board.pdm.dat" },
};

/// Route both pins to the PDM-IF. Stops at the first refusal so a conflicting
/// route is reported against the pin that actually clashed.
pub fn routeAll() u16 {
    for (routes) |route| {
        const err = hal.ra8_pfs_route_peripheral(route.pin, vocab.Psel.pdm, route.owner);
        if (err != Err.ok) return err;
    }
    return Err.ok;
}

test "the clock pin is P8_12" {
    try std.testing.expectEqual(@as(u16, (8 << 8) | 12), pdm_pins.clk);
}

const std = @import("std");
const pdm_pins = @This();

const TestErr = struct {
    const ok: u32 = 0;
    const gpio_conflict: u32 = 0x501;
};

var routed_pins: [8]u16 = undefined;
var routed_psel: [8]u32 = undefined;
var routed_owner: [8][]const u8 = undefined;
var routed: usize = 0;
var fail_at: usize = 0xFF;

fn reset() void {
    pdm_pins.setHooks(.{
        .pfs_route_peripheral = &mockPfsRoute,
    });
    routed = 0;
    fail_at = 0xFF;
}

fn mockPfsRoute(pin: u16, psel: u8, owner: [*:0]const u8) u16 {
    if (routed == fail_at) return TestErr.gpio_conflict;
    routed_pins[routed] = pin;
    routed_psel[routed] = psel;
    routed_owner[routed] = std.mem.span(owner);
    routed += 1;
    return TestErr.ok;
}

test "the data pin is P5_2" {
    try std.testing.expectEqual(@as(u16, (5 << 8) | 2), pdm_pins.dat);
}

test "both microphone pins are in the route table" {
    try std.testing.expectEqual(@as(usize, 2), pdm_pins.routes.len);
}

test "routing both pins reports ok" {
    reset();
    try std.testing.expectEqual(TestErr.ok, pdm_pins.routeAll());
}

test "both pins are routed" {
    reset();
    _ = pdm_pins.routeAll();
    try std.testing.expectEqual(@as(usize, 2), routed);
}

test "the clock pin is routed first" {
    reset();
    _ = pdm_pins.routeAll();
    try std.testing.expectEqual(pdm_pins.clk, routed_pins[0]);
    try std.testing.expectEqual(pdm_pins.dat, routed_pins[1]);
}

test "both pins go to the PDM-IF function" {
    reset();
    _ = pdm_pins.routeAll();
    try std.testing.expectEqual(@as(u32, 0x1B), routed_psel[0]);
    try std.testing.expectEqual(@as(u32, 0x1B), routed_psel[1]);
}

test "each pin carries its own owner string" {
    reset();
    _ = pdm_pins.routeAll();
    try std.testing.expectEqualStrings("board.pdm.clk", routed_owner[0]);
    try std.testing.expectEqualStrings("board.pdm.dat", routed_owner[1]);
}

test "a conflict on the clock pin is returned" {
    reset();
    fail_at = 0;
    try std.testing.expectEqual(TestErr.gpio_conflict, pdm_pins.routeAll());
}

test "a conflict on the clock pin stops before the data pin" {
    reset();
    fail_at = 0;
    _ = pdm_pins.routeAll();
    try std.testing.expectEqual(@as(usize, 0), routed);
}

test "a conflict on the data pin is returned" {
    reset();
    fail_at = 1;
    try std.testing.expectEqual(TestErr.gpio_conflict, pdm_pins.routeAll());
}

test "a conflict on the data pin still leaves the clock pin routed" {
    reset();
    fail_at = 1;
    _ = pdm_pins.routeAll();
    try std.testing.expectEqual(@as(usize, 1), routed);
    try std.testing.expectEqual(pdm_pins.clk, routed_pins[0]);
}
