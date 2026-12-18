// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host-test deterministic time source implementation.

const c = @import("mocks_src_compat");

const fake_time_cpu_hz: u32 = 1_000_000;

export fn ra8_fake_time_reset() callconv(.c) void {
    _ = c.ra8_time_init(fake_time_cpu_hz);
}

export fn ra8_fake_time_advance_ms(n: u32) callconv(.c) void {
    var i: u32 = 0;
    while (i < n) : (i += 1) {
        c.ra8_time_on_tick();
    }
}
