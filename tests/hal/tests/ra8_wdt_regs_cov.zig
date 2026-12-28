//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage tests for the WDT register helpers (`ra8_regs.wdt`).

const std = @import("std");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");

test "ra8_wdt_for(k_ra8_wdt1) returns WDT1 base address" {
    mocks.ra8_fake_mmap_reset();
    const p = soc.wdt.ra8_wdt_for(soc.wdt.ra8_wdt1);
    try std.testing.expectEqual(@as(usize, soc.wdt.ra8_wdt1_base_addr), @intFromPtr(p));
}

test "ra8_wdt_for(k_ra8_wdt_instance_count) falls back to WDT0 base" {
    mocks.ra8_fake_mmap_reset();
    const p = soc.wdt.ra8_wdt_for(soc.wdt.ra8_wdt_instance_count);
    try std.testing.expectEqual(@as(usize, soc.wdt.ra8_wdt0_base_addr), @intFromPtr(p));
}

test "ra8_wdt_refresh_instance(k_ra8_wdt1) writes 0xFF to WDT1 WDTRR" {
    mocks.ra8_fake_mmap_reset();
    soc.wdt.ra8_wdt_refresh_instance(soc.wdt.ra8_wdt1);
    try std.testing.expectEqual(@as(u8, soc.wdt.ra8_wdt_refresh_b), soc.wdt.ra8_wdt_for(soc.wdt.ra8_wdt1).*.WDTRR);
}

test "ra8_wdt_refresh_instance(k_ra8_wdt_instance_count) falls back to WDT0" {
    mocks.ra8_fake_mmap_reset();
    soc.wdt.ra8_wdt_refresh_instance(soc.wdt.ra8_wdt_instance_count);
    try std.testing.expectEqual(@as(u8, soc.wdt.ra8_wdt_refresh_b), soc.wdt.ra8_wdt_for(soc.wdt.ra8_wdt0).*.WDTRR);
}
