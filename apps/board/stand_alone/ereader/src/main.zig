// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! CPU0 (M85) Secure world bootloader/fallback for `apps/board/stand_alone/ereader`.
//!
//! On normal execution, this function is not reached because SystemInit calls
//! `ra8_trustzone_init`, which configures the SAU regions and transitions the
//! CPU to the Non-Secure world to run the actual e-reader firmware. If the
//! transition fails or is bypassed, `main()` runs as a fallback, increments a
//! diagnostic counter, and parks the CPU safely.

pub export var g_ra8_secure_fallback_count: u32 = 0;

pub export fn main() callconv(.c) void {
    @as(*volatile u32, &g_ra8_secure_fallback_count).* = 1;
    while (true) {
        asm volatile ("nop");
    }
}
