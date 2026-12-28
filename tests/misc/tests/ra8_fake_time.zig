// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_fake_time`.

const std = @import("std");
const fw_core = @import("fw_core");
const mocks = @import("ra8_test_mocks");

const t_advance_short: u32 = 10;
const t_advance_odd: u32 = 42;
const t_advance_half_s: u32 = 500;
const t_advance_one_s: u32 = 1000;

test "ra8_fake_time_reset: tick counter back to zero" {
    mocks.ra8_fake_time_reset();
    mocks.ra8_fake_time_advance_ms(t_advance_half_s);
    try std.testing.expectEqual(@as(u32, 500), fw_core.time.ms());

    mocks.ra8_fake_time_reset();
    try std.testing.expectEqual(@as(u32, 0), fw_core.time.ms());
}

test "ra8_fake_time_advance_ms: tick counter tracks argument" {
    mocks.ra8_fake_time_reset();

    mocks.ra8_fake_time_advance_ms(1);
    try std.testing.expectEqual(@as(u32, 1), fw_core.time.ms());

    mocks.ra8_fake_time_advance_ms(t_advance_short);
    try std.testing.expectEqual(@as(u32, 11), fw_core.time.ms());

    mocks.ra8_fake_time_advance_ms(t_advance_one_s);
    try std.testing.expectEqual(@as(u32, 1011), fw_core.time.ms());
}

test "ra8_fake_time_advance_ms(0) is a no-op" {
    mocks.ra8_fake_time_reset();
    mocks.ra8_fake_time_advance_ms(t_advance_odd);
    mocks.ra8_fake_time_advance_ms(0);
    try std.testing.expectEqual(@as(u32, 42), fw_core.time.ms());
}
