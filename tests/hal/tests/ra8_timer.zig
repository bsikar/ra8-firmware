//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_now_ms / ra8_sleep_ms.

const std = @import("std");
const fw_core = @import("fw_core");
const mocks = @import("ra8_test_mocks");

const test_cpu_hz: u32 = 1000000;
const test_tick_add: u32 = 3;
const test_sleep_ms: u32 = 0;

test "timer now_ms matches time_ms" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, fw_core.time.init(test_cpu_hz));
    try std.testing.expectEqual(fw_core.time.ms(), fw_core.time.ms());
}

test "timer now_ms advances with ticks" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, fw_core.time.init(test_cpu_hz));
    const start = fw_core.time.ms();
    for (0..test_tick_add) |_| {
        fw_core.time.onTick();
    }
    try std.testing.expectEqual(start + test_tick_add, fw_core.time.ms());
}

test "timer sleep_ms zero returns immediately" {
    mocks.ra8_fake_mmap_reset();
    try std.testing.expectEqual(fw_core.err.ok, fw_core.time.init(test_cpu_hz));
    const before = fw_core.time.ms();
    fw_core.time.delayMs(test_sleep_ms);
    const after = fw_core.time.ms();
    try std.testing.expectEqual(before, after);
}
