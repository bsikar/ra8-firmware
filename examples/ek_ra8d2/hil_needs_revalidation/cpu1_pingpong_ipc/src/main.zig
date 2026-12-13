//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! CPU0 (M85) Secure fallback entry for the TZ ping-pong demo.
//! [Ring 1 / app] {World: S}
//!
//! On the happy path this function is never reached: SystemInit calls
//! ra8_trustzone_init, which programmes the SAU, writes IPCSAR=0x00050000,
//! releases CPU1 via ra8_cpu1_release, then BLXNS-es into the NS image at
//! 0x12080000 (ns_reset_handler in ns_main.zig).

comptime {
    _ = @import("ns_main.zig");
}

/// Bench diagnostic: stays 0 on happy path because BLXNS never returns.
pub export var g_cpu1_pingpong_s_fallback_count: u32 = 0;

/// CPU0 S-side fallback entry point.
export fn main() callconv(.c) void {
    const fallback: *volatile u32 = &g_cpu1_pingpong_s_fallback_count;
    fallback.* = 1;
    while (true) {
        asm volatile ("nop");
    }
}
