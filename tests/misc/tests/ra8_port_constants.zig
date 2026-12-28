// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_port_constants`.

const std = @import("std");
const c = @import("periph_test_helpers.zig");

test "LED constants decode correctly" {
    try std.testing.expectEqual(c.ra8_port_6, c.RA8_PIN_PORT(c.ra8_pin_led1));
    try std.testing.expectEqual(@as(c.Ra8Pin, 0), c.RA8_PIN_PIN(c.ra8_pin_led1));

    try std.testing.expectEqual(c.ra8_port_3, c.RA8_PIN_PORT(c.ra8_pin_led2));
    try std.testing.expectEqual(@as(c.Ra8Pin, 3), c.RA8_PIN_PIN(c.ra8_pin_led2));

    try std.testing.expectEqual(c.ra8_port_10, c.RA8_PIN_PORT(c.ra8_pin_led3));
    try std.testing.expectEqual(@as(c.Ra8Pin, 7), c.RA8_PIN_PIN(c.ra8_pin_led3));
}

test "RA8_PIN roundtrip" {
    const p: c.Ra8PortPin = c.RA8_PIN(c.ra8_port_2, c.ra8_pin_5);
    try std.testing.expectEqual(@as(c.Ra8Port, 2), c.RA8_PIN_PORT(p));
    try std.testing.expectEqual(@as(c.Ra8Pin, 5), c.RA8_PIN_PIN(p));
}

test "port count invariants" {
    try std.testing.expectEqual(15, c.ra8_port_count);
    try std.testing.expectEqual(14, c.ra8_port_max);
    try std.testing.expectEqual(16, c.ra8_pin_count);
    try std.testing.expectEqual(15, c.ra8_pin_max);
}
