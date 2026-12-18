//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_now_ms / ra8_sleep_ms.

const std = @import("std");
const c = @import("hal_part2_compat");

const k_test_cpu_hz: u32 = 1000000;
const k_test_tick_add: u32 = 3;
const k_test_sleep_ms: u32 = 0;

test "timer now_ms matches time_ms" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_time_init(k_test_cpu_hz));
    try std.testing.expectEqual(c.ra8_time_ms(), c.ra8_now_ms());
}

test "timer now_ms advances with ticks" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_time_init(k_test_cpu_hz));
    const start = c.ra8_now_ms();
    for (0..k_test_tick_add) |_| {
        c.ra8_time_on_tick();
    }
    try std.testing.expectEqual(start + k_test_tick_add, c.ra8_now_ms());
}

test "timer sleep_ms zero returns immediately" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_time_init(k_test_cpu_hz));
    const before = c.ra8_now_ms();
    c.ra8_sleep_ms(k_test_sleep_ms);
    const after = c.ra8_now_ms();
    try std.testing.expectEqual(before, after);
}
