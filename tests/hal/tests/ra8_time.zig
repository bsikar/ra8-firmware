//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the SysTick tick counter (`fw_core.time`).

const std = @import("std");
const fw_core = @import("fw_core");

const t_source_hz: u32 = 1000000;

test "ra8_time_init rejects 0 Hz" {
    try std.testing.expectEqual(fw_core.err.invalid_arg, fw_core.time.init(0));
}

test "ra8_time_init accepts sane cpu_hz" {
    try std.testing.expectEqual(fw_core.err.ok, fw_core.time.init(1000000));
}

test "tick counter advances on on_tick" {
    try std.testing.expectEqual(fw_core.err.ok, fw_core.time.init(t_source_hz));
    const start = fw_core.time.ms();
    fw_core.time.onTick();
    fw_core.time.onTick();
    fw_core.time.onTick();
    try std.testing.expectEqual(start + 3, fw_core.time.ms());
}

test "short aliases forward to systick" {
    try std.testing.expectEqual(fw_core.err.ok, fw_core.time.init(t_source_hz));
    try std.testing.expectEqual(fw_core.time.ms(), fw_core.time.ms());
}

test "ra8_time_init rejects cpu_hz that yields reload=0" {
    try std.testing.expectEqual(fw_core.err.invalid_arg, fw_core.time.init(1001));
    try std.testing.expectEqual(fw_core.err.invalid_arg, fw_core.time.init(1999));
}

test "SysTick_Handler increments tick counter" {
    try std.testing.expectEqual(fw_core.err.ok, fw_core.time.init(t_source_hz));
    const before = fw_core.time.ms();
    fw_core.time.systickHandler();
    fw_core.time.systickHandler();
    try std.testing.expectEqual(before + 2, fw_core.time.ms());
}
