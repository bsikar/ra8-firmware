// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/core/src/test_ra8_time_interface_systick.c`.

const std = @import("std");
const c = @import("c");
const ra8_core = @import("ra8_core");

const k_time_if_ticks_short: u32 = 3;
const k_time_if_ticks_long: u32 = 17;
const k_time_if_delay_zero: u32 = 0;
const k_time_if_ctx_sentinel: u32 = 0xA5A5A5A5;

var s_ctx_sentinel: u32 = k_time_if_ctx_sentinel;

fn internalAdvanceTicks(n: u32) void {
    for (0..n) |_| {
        c.ra8_time_on_tick();
    }
}

test "g_ra8_time_interface_systick is defined and populated" {
    try std.testing.expect(@intFromPtr(&ra8_core.time_interface.g_ra8_time_interface_systick) != 0);
    try std.testing.expect(ra8_core.time_interface.g_ra8_time_interface_systick.now_ms != null);
    try std.testing.expect(ra8_core.time_interface.g_ra8_time_interface_systick.delay_ms != null);
    try std.testing.expect(ra8_core.time_interface.g_ra8_time_interface_systick.ctx == null);
}

test "now_ms tracks the SysTick counter" {
    const before = ra8_core.time_interface.g_ra8_time_interface_systick.now_ms.?(ra8_core.time_interface.g_ra8_time_interface_systick.ctx);
    internalAdvanceTicks(k_time_if_ticks_short);
    const after = ra8_core.time_interface.g_ra8_time_interface_systick.now_ms.?(ra8_core.time_interface.g_ra8_time_interface_systick.ctx);
    try std.testing.expectEqual(k_time_if_ticks_short, after -% before);
}

test "now_ms agrees with ra8_time_ms" {
    try std.testing.expectEqual(c.ra8_time_ms(), ra8_core.time_interface.g_ra8_time_interface_systick.now_ms.?(null));
    internalAdvanceTicks(k_time_if_ticks_long);
    try std.testing.expectEqual(c.ra8_time_ms(), ra8_core.time_interface.g_ra8_time_interface_systick.now_ms.?(null));
}

test "forwarders ignore the ctx argument" {
    const with_null = ra8_core.time_interface.g_ra8_time_interface_systick.now_ms.?(null);
    const with_ptr = ra8_core.time_interface.g_ra8_time_interface_systick.now_ms.?(&s_ctx_sentinel);
    try std.testing.expectEqual(with_null, with_ptr);
    try std.testing.expectEqual(k_time_if_ctx_sentinel, s_ctx_sentinel);
}

test "delay_ms(0) returns without moving the counter" {
    const before = c.ra8_time_ms();
    ra8_core.time_interface.g_ra8_time_interface_systick.delay_ms.?(
        ra8_core.time_interface.g_ra8_time_interface_systick.ctx,
        k_time_if_delay_zero,
    );
    try std.testing.expectEqual(before, c.ra8_time_ms());
}
