// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_port_constants.c`.

const std = @import("std");
const c = @import("misc_part2_periph_compat");

test "LED constants decode correctly" {
    try std.testing.expectEqual(c.k_ra8_port_6, c.RA8_PIN_PORT(c.k_ra8_pin_led1));
    try std.testing.expectEqual(@as(c.ra8_pin_t, 0), c.RA8_PIN_PIN(c.k_ra8_pin_led1));

    try std.testing.expectEqual(c.k_ra8_port_3, c.RA8_PIN_PORT(c.k_ra8_pin_led2));
    try std.testing.expectEqual(@as(c.ra8_pin_t, 3), c.RA8_PIN_PIN(c.k_ra8_pin_led2));

    try std.testing.expectEqual(c.k_ra8_port_10, c.RA8_PIN_PORT(c.k_ra8_pin_led3));
    try std.testing.expectEqual(@as(c.ra8_pin_t, 7), c.RA8_PIN_PIN(c.k_ra8_pin_led3));
}

test "RA8_PIN roundtrip" {
    const p: c.ra8_port_pin_t = c.RA8_PIN(c.k_ra8_port_2, c.k_ra8_pin_5);
    try std.testing.expectEqual(@as(c.ra8_port_t, 2), c.RA8_PIN_PORT(p));
    try std.testing.expectEqual(@as(c.ra8_pin_t, 5), c.RA8_PIN_PIN(p));
}

test "port count invariants" {
    try std.testing.expectEqual(15, c.k_ra8_port_count);
    try std.testing.expectEqual(14, c.k_ra8_port_max);
    try std.testing.expectEqual(16, c.k_ra8_pin_count);
    try std.testing.expectEqual(15, c.k_ra8_pin_max);
}
