//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Layer-3 switch driver state (RA8FW-535, ported from ra8_layer3_switch.c).
//! Open/close bookkeeping only: route programming is not supported yet, so
//! route add/delete on an open switch answer not_supported, as before.

/// `ra8_layer3_switch_cfg_t` (inc/ra8_layer3_switch.h).
pub const Cfg = extern struct {
    port_count: u8,
    mtu_bytes: u16,
    promiscuous: u8,
};

/// `ra8_layer3_switch_route_t` (inc/ra8_layer3_switch.h).
pub const Route = extern struct {
    dst_ip: u32,
    mask: u32,
    egress_port: u8,
};

pub const Error = error{ InvalidArg, Exists, NotInitialized, NotSupported, InvalidState };

pub const State = struct {
    opened: bool = false,
    promiscuous: bool = false,

    /// Validate `cfg` (port count, then MTU), then refuse a second open.
    pub fn open(self: *State, cfg: Cfg) Error!void {
        if (cfg.port_count == 0) return error.InvalidArg;
        if (cfg.mtu_bytes == 0) return error.InvalidArg;
        if (self.opened) return error.Exists;
        self.opened = true;
        self.promiscuous = cfg.promiscuous != 0;
    }

    /// Route add and delete share one rule: closed is not_initialized, open
    /// is not_supported.
    pub fn route(self: *const State) Error!void {
        if (!self.opened) return error.NotInitialized;
        return error.NotSupported;
    }

    pub fn close(self: *State) Error!void {
        if (!self.opened) return error.InvalidState;
        self.* = .{};
    }
};

// --- tests ---

const std = @import("std");
const l3 = @This();

const good: l3.Cfg = .{ .port_count = 3, .mtu_bytes = 1500, .promiscuous = 1 };

test "open refuses zero ports, then a zero MTU, and leaves the switch closed" {
    var state: l3.State = .{};
    try std.testing.expectError(error.InvalidArg, state.open(.{ .port_count = 0, .mtu_bytes = 0, .promiscuous = 0 }));
    try std.testing.expectError(error.InvalidArg, state.open(.{ .port_count = 1, .mtu_bytes = 0, .promiscuous = 0 }));
    try std.testing.expect(!state.opened);
}

test "open records promiscuous mode and refuses a second open" {
    var state: l3.State = .{};
    try state.open(good);
    try std.testing.expect(state.opened and state.promiscuous);
    try std.testing.expectError(error.Exists, state.open(good));
}

test "close resets both flags and refuses a second close" {
    var state: l3.State = .{};
    try state.open(good);
    try state.close();
    try std.testing.expect(!state.opened and !state.promiscuous);
    try std.testing.expectError(error.InvalidState, state.close());
}

test "routes are not_initialized while closed and not_supported once open" {
    var state: l3.State = .{};
    try std.testing.expectError(error.NotInitialized, state.route());
    try state.open(.{ .port_count = 1, .mtu_bytes = 64, .promiscuous = 0 });
    try std.testing.expect(!state.promiscuous);
    try std.testing.expectError(error.NotSupported, state.route());
}

test "cfg and route match the C header layouts" {
    try std.testing.expectEqual(@as(usize, 6), @sizeOf(l3.Cfg));
    try std.testing.expectEqual(@as(usize, 2), @offsetOf(l3.Cfg, "mtu_bytes"));
    try std.testing.expectEqual(@as(usize, 4), @offsetOf(l3.Cfg, "promiscuous"));
    try std.testing.expectEqual(@as(usize, 12), @sizeOf(l3.Route));
    try std.testing.expectEqual(@as(usize, 8), @offsetOf(l3.Route, "egress_port"));
}
