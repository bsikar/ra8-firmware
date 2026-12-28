// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host-test deterministic time source implementation.

const fw_core = @import("fw_core");

const fake_time_cpu_hz: u32 = 1_000_000;

pub fn reset() void {
    _ = fw_core.time.init(fake_time_cpu_hz);
}

pub fn advanceMs(n: u32) void {
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        fw_core.time.onTick();
    }
}

pub const ra8_fake_time_reset = reset;
pub const ra8_fake_time_advance_ms = advanceMs;
