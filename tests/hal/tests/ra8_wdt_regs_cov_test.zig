//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage tests for the WDT register helpers (`ra8_soc.wdt`).

const std = @import("std");
const c = @import("hal_part2_compat");

test "ra8_wdt_for(k_ra8_wdt1) returns WDT1 base address" {
    c.ra8_fake_mmap_reset();
    const p = c.ra8_wdt_for(c.k_ra8_wdt1);
    try std.testing.expectEqual(@as(usize, c.k_ra8_wdt1_base_addr), @intFromPtr(p));
}

test "ra8_wdt_for(k_ra8_wdt_instance_count) falls back to WDT0 base" {
    c.ra8_fake_mmap_reset();
    const p = c.ra8_wdt_for(c.k_ra8_wdt_instance_count);
    try std.testing.expectEqual(@as(usize, c.k_ra8_wdt0_base_addr), @intFromPtr(p));
}

test "ra8_wdt_refresh_instance(k_ra8_wdt1) writes 0xFF to WDT1 WDTRR" {
    c.ra8_fake_mmap_reset();
    c.ra8_wdt_refresh_instance(c.k_ra8_wdt1);
    try std.testing.expectEqual(@as(u8, c.k_ra8_wdt_refresh_b), c.ra8_wdt_for(c.k_ra8_wdt1).*.WDTRR);
}

test "ra8_wdt_refresh_instance(k_ra8_wdt_instance_count) falls back to WDT0" {
    c.ra8_fake_mmap_reset();
    c.ra8_wdt_refresh_instance(c.k_ra8_wdt_instance_count);
    try std.testing.expectEqual(@as(u8, c.k_ra8_wdt_refresh_b), c.ra8_wdt_for(c.k_ra8_wdt0).*.WDTRR);
}
