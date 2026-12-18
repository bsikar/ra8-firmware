//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the SysTick tick counter (`fw_core.time`).

const std = @import("std");
const c = @import("hal_part2_compat");

extern fn SysTick_Handler() callconv(.c) void;

const k_t_source_hz: u32 = 1000000;

test "ra8_time_init rejects 0 Hz" {
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_time_init(0));
}

test "ra8_time_init accepts sane cpu_hz" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_time_init(1000000));
}

test "tick counter advances on on_tick" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_time_init(k_t_source_hz));
    const start = c.ra8_time_ms();
    c.ra8_time_on_tick();
    c.ra8_time_on_tick();
    c.ra8_time_on_tick();
    try std.testing.expectEqual(start + 3, c.ra8_time_ms());
}

test "short aliases forward to systick" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_time_init(k_t_source_hz));
    try std.testing.expectEqual(c.ra8_time_ms(), c.ra8_now_ms());
}

test "ra8_time_init rejects cpu_hz that yields reload=0" {
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_time_init(1001));
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, c.ra8_time_init(1999));
}

test "SysTick_Handler increments tick counter" {
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_time_init(k_t_source_hz));
    const before = c.ra8_time_ms();
    SysTick_Handler();
    SysTick_Handler();
    try std.testing.expectEqual(before + 2, c.ra8_time_ms());
}
