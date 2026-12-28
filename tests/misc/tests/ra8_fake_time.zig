// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_fake_time`.

const std = @import("std");
const c = @import("misc_part2_api");

const t_advance_short: u32 = 10;
const t_advance_odd: u32 = 42;
const t_advance_half_s: u32 = 500;
const t_advance_one_s: u32 = 1000;

test "ra8_fake_time_reset: tick counter back to zero" {
    c.ra8_fake_time_reset();
    c.ra8_fake_time_advance_ms(t_advance_half_s);
    try std.testing.expectEqual(@as(u32, 500), c.ra8_time_ms());

    c.ra8_fake_time_reset();
    try std.testing.expectEqual(@as(u32, 0), c.ra8_time_ms());
}

test "ra8_fake_time_advance_ms: tick counter tracks argument" {
    c.ra8_fake_time_reset();

    c.ra8_fake_time_advance_ms(1);
    try std.testing.expectEqual(@as(u32, 1), c.ra8_time_ms());

    c.ra8_fake_time_advance_ms(t_advance_short);
    try std.testing.expectEqual(@as(u32, 11), c.ra8_time_ms());

    c.ra8_fake_time_advance_ms(t_advance_one_s);
    try std.testing.expectEqual(@as(u32, 1011), c.ra8_time_ms());
}

test "ra8_fake_time_advance_ms(0) is a no-op" {
    c.ra8_fake_time_reset();
    c.ra8_fake_time_advance_ms(t_advance_odd);
    c.ra8_fake_time_advance_ms(0);
    try std.testing.expectEqual(@as(u32, 42), c.ra8_time_ms());
}
