// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: GPT free-run + counter snapshot delta.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");

const timer_poison_out: u32 = 0xAAAA_AAAA;
const t_timer_period: u32 = 0xFFFF_FFFF;
const t_timer_wrap_max: u32 = 0xFFFF_FFFF;
const t_timer_channel: u8 = 0;

fn delta(start: u32, stop: u32) u32 {
    if (stop >= start) {
        return stop - start;
    }
    return t_timer_wrap_max - start + stop + 1;
}

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
}

// MC/DC: Decision `ra8_gpt_start_free_run != ok` (valid channel + period vector).
test "timer_capture_demo: free-run init ok" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_mstp_init());
    try std.testing.expectEqual(err.ok, hal.direct.ra8_gpt_start_free_run(t_timer_channel, t_timer_period));
}

// MC/DC: Decision `ra8_gpt_read != ok` (non-NULL out vector).
test "timer_capture_demo: read counter ok" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_mstp_init());
    try std.testing.expectEqual(err.ok, hal.direct.ra8_gpt_start_free_run(t_timer_channel, t_timer_period));
    var out: u32 = timer_poison_out;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_gpt_read(t_timer_channel, &out));
}

// MC/DC: Decision `out == nullptr` (NULL vector).
test "timer_capture_demo: NULL read rejected" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_mstp_init());
    try std.testing.expectEqual(err.ok, hal.direct.ra8_gpt_start_free_run(t_timer_channel, t_timer_period));
    try std.testing.expect(hal.abi.ra8_gpt_read(t_timer_channel, null) != err.ok);
}

// MC/DC: Decision `stop >= start` (no-wrap, equal, and wrap vectors).
test "timer_capture_demo: delta covers no-wrap + wrap" {
    try std.testing.expectEqual(@as(u32, 100), delta(50, 150));
    try std.testing.expectEqual(@as(u32, 0), delta(0, 0));
    const wrap = delta(0xFFFF_FFF0, 0x10);
    try std.testing.expectEqual(@as(u32, 0x20), wrap);
}
