//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the secure-side watchdog NSC veneers (ra8_nsc_wdt.c).

const std = @import("std");
const c = @import("net_test_compat");

const k_t_wdtrr_sentinel: u8 = 0x42;

test "ra8_nsc_wdt_start arms the secure WDT" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_wdt_start());
}

test "ra8_nsc_wdt_refresh writes the WDTRR unlock byte" {
    c.ra8_fake_mmap_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_nsc_wdt_start());

    const reg: *volatile c.r_wdt_regs_t = @ptrCast(c.ra8_wdt());
    reg.WDTRR = k_t_wdtrr_sentinel;
    c.ra8_nsc_wdt_refresh();
    // The unlock sequence writes 0x00 then 0xFF; the last byte latched is 0xFF.
    try std.testing.expectEqual(c.k_ra8_wdt_refresh_b, reg.WDTRR);
}
