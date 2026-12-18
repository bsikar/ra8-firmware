// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: IWDT window-mode refresh demo.
//! Mirrors examples/ek_ra8d2/hw_validated/hil/iwdt_demo/src/main.c bring-up.

const std = @import("std");
const c = @import("mocks_part1_compat");

const k_test_iwdt_window_low: u16 = 0x0400;
const k_test_iwdt_window_high: u16 = 0x0C00;
const k_test_iwdt_below: u16 = 0x0100;
const k_test_iwdt_inside: u16 = 0x0800;
const k_test_iwdt_above: u16 = 0x1000;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
}

fn inWindow(counter: u16) bool {
    return (counter >= k_test_iwdt_window_low) and (counter <= k_test_iwdt_window_high);
}

// Golden bring-up: init + counter read + refresh + status clear.
test "iwdt_demo: init + counter + refresh + clear" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_iwdt_init());
    var counter: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_iwdt_get_counter(&counter));
    c.ra8_iwdt_refresh_deferred();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_iwdt_clear_status());
}

// NULL counter pointer rejected by `ra8_iwdt_get_counter`.
test "iwdt_demo: NULL counter pointer rejected" {
    resetWorld();
    _ = c.ra8_iwdt_init();
    try std.testing.expect(c.ra8_iwdt_get_counter(null) != c.k_ra8_ok);
}

// Window-membership predicate -- MC/DC for `counter >= window_low && counter <= window_high`.
test "iwdt_demo: window predicate MC/DC" {
    resetWorld();
    try std.testing.expect(inWindow(k_test_iwdt_inside));
    try std.testing.expect(!inWindow(k_test_iwdt_below));
    try std.testing.expect(!inWindow(k_test_iwdt_above));
}
