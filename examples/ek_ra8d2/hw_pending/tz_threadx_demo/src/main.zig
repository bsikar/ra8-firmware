// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! CPU0 (M85) Secure world fallback for `tz_threadx_demo`.

pub export var g_tz_threadx_demo_fallback_count: u32 = 0;

pub export fn main() callconv(.c) void {
    @as(*volatile u32, &g_tz_threadx_demo_fallback_count).* = 1;
    while (true) {
        asm volatile ("nop");
    }
}
