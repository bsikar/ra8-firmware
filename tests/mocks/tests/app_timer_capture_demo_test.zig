// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: GPT free-run + counter snapshot delta.

const std = @import("std");
const c = @import("mocks_part2_compat");

const k_timer_poison_out: u32 = 0xAAAA_AAAA;
const k_t_timer_period: u32 = 0xFFFF_FFFF;
const k_t_timer_wrap_max: u32 = 0xFFFF_FFFF;
const k_t_timer_channel: u8 = 0;

fn delta(start: u32, stop: u32) u32 {
    if (stop >= start) {
        return stop - start;
    }
    return k_t_timer_wrap_max - start + stop + 1;
}

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
}

// MC/DC: Decision `ra8_gpt_start_free_run != ok` (valid channel + period vector).
test "timer_capture_demo: free-run init ok" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_start_free_run(k_t_timer_channel, k_t_timer_period));
}

// MC/DC: Decision `ra8_gpt_read != ok` (non-NULL out vector).
test "timer_capture_demo: read counter ok" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_start_free_run(k_t_timer_channel, k_t_timer_period));
    var out: u32 = k_timer_poison_out;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_read(k_t_timer_channel, &out));
}

// MC/DC: Decision `out == nullptr` (NULL vector).
test "timer_capture_demo: NULL read rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_gpt_start_free_run(k_t_timer_channel, k_t_timer_period));
    try std.testing.expect(c.ra8_gpt_read(k_t_timer_channel, null) != c.k_ra8_ok);
}

// MC/DC: Decision `stop >= start` (no-wrap, equal, and wrap vectors).
test "timer_capture_demo: delta covers no-wrap + wrap" {
    try std.testing.expectEqual(@as(u32, 100), delta(50, 150));
    try std.testing.expectEqual(@as(u32, 0), delta(0, 0));
    const wrap = delta(0xFFFF_FFF0, 0x10);
    try std.testing.expectEqual(@as(u32, 0x20), wrap);
}
