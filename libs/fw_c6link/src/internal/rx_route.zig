//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Where one well-formed received frame's payload goes.
//!
//! The co-processor multiplexes three unrelated conversations onto one SPI
//! link and tells them apart by an interface number in the frame header.
//! Control-plane frames belong to the RPC decoder, station and access-point
//! frames to the Ethernet receive callback, and everything else is counted
//! and dropped. `fw_c6link_dispatch_abi.zig` reads the frame and hands the
//! payload over; this is the decision in the middle of it.

/// Interface numbers as the vendored esp-hosted header orders them.
///
/// `esp_hosted_interface.h` declares them as an unnamed enum, so the host
/// side only ever sees the byte. These names mirror that order so a reader
/// can check the two against each other without decoding ordinals.
pub const If = struct {
    pub const invalid: u8 = 0;
    pub const sta: u8 = 1;
    pub const ap: u8 = 2;
    pub const serial: u8 = 3;
    pub const hci: u8 = 4;
    pub const privileged: u8 = 5;
    pub const diagnostic: u8 = 6;
    pub const ethernet: u8 = 7;
    pub const max: u8 = 8;
};

/// The one consumer a frame is offered to.
///
/// `priv` handles `ESP_PRIV_IF` frames: validated `ESP_PRIV_EVENT_INIT`
/// boot announcements are emitted as `k_ra8_c6link_event_boot` (RA8FW-276),
/// while any non-INIT payload falls back to `unrouted` counting.
pub const Route = enum(u8) {
    rpc = 0,
    ethernet = 1,
    counted = 2,
    hci = 3,
    priv = 4,
};

/// Which consumer this interface number belongs to.
pub fn routeFor(if_type: u8) Route {
    return switch (if_type) {
        If.serial => .rpc,
        If.sta, If.ap => .ethernet,
        If.hci => .hci,
        If.privileged => .priv,
        else => .counted,
    };
}

// --- tests ---

const std = @import("std");
const testing = std.testing;

test "the serial interface carries the control plane" {
    try std.testing.expectEqual(Route.rpc, routeFor(If.serial));
}

test "the station interface carries ethernet data" {
    try std.testing.expectEqual(Route.ethernet, routeFor(If.sta));
}

test "the access-point interface carries ethernet data" {
    try std.testing.expectEqual(Route.ethernet, routeFor(If.ap));
}

test "the privileged interface routes to the privileged INIT handler" {
    try std.testing.expectEqual(Route.priv, routeFor(If.privileged));
}

test "the invalid interface is counted" {
    try std.testing.expectEqual(Route.counted, routeFor(If.invalid));
}

test "the bluetooth interface carries HCI data" {
    try std.testing.expectEqual(Route.hci, routeFor(If.hci));
}

test "the diagnostic interface is counted" {
    try std.testing.expectEqual(Route.counted, routeFor(If.diagnostic));
}

test "the wired ethernet interface is counted, this build never offers it" {
    try std.testing.expectEqual(Route.counted, routeFor(If.ethernet));
}

test "the end marker is counted" {
    try std.testing.expectEqual(Route.counted, routeFor(If.max));
}

test "every byte past the declared interfaces is counted" {
    var if_type: u8 = If.max;
    while (if_type < 255) : (if_type += 1) {
        try std.testing.expectEqual(Route.counted, routeFor(if_type));
    }
    try std.testing.expectEqual(Route.counted, routeFor(255));
}

test "exactly five interfaces route anywhere but the counter" {
    var routed: usize = 0;
    var if_type: u8 = 0;
    while (true) : (if_type += 1) {
        if (routeFor(if_type) != .counted) routed += 1;
        if (if_type == 255) break;
    }
    try std.testing.expectEqual(@as(usize, 5), routed);
}

test "the route ordinals are the ABI the C side reads back" {
    try std.testing.expectEqual(@as(u8, 0), @backingInt(Route.rpc));
    try std.testing.expectEqual(@as(u8, 1), @backingInt(Route.ethernet));
    try std.testing.expectEqual(@as(u8, 2), @backingInt(Route.counted));
    try std.testing.expectEqual(@as(u8, 3), @backingInt(Route.hci));
    try std.testing.expectEqual(@as(u8, 4), @backingInt(Route.priv));
}

test "the interface numbers mirror the vendored header order" {
    try std.testing.expectEqual(@as(u8, 0), If.invalid);
    try std.testing.expectEqual(@as(u8, 1), If.sta);
    try std.testing.expectEqual(@as(u8, 2), If.ap);
    try std.testing.expectEqual(@as(u8, 3), If.serial);
    try std.testing.expectEqual(@as(u8, 4), If.hci);
    try std.testing.expectEqual(@as(u8, 5), If.privileged);
    try std.testing.expectEqual(@as(u8, 6), If.diagnostic);
    try std.testing.expectEqual(@as(u8, 7), If.ethernet);
    try std.testing.expectEqual(@as(u8, 8), If.max);
}
