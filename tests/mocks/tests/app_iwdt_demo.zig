// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: IWDT window-mode refresh demo.
//! Mirrors examples/ek_ra8d2/iwdt_demo/src/main bring-up.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");

const test_iwdt_window_low: u16 = 0x0400;
const test_iwdt_window_high: u16 = 0x0C00;
const test_iwdt_below: u16 = 0x0100;
const test_iwdt_inside: u16 = 0x0800;
const test_iwdt_above: u16 = 0x1000;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
}

fn inWindow(counter: u16) bool {
    return (counter >= test_iwdt_window_low) and (counter <= test_iwdt_window_high);
}

// Golden bring-up: init + counter read + refresh + status clear.
test "iwdt_demo: init + counter + refresh + clear" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.direct.ra8_iwdt_init());
    var counter: u16 = 0;
    try std.testing.expectEqual(err.ok, hal.direct.ra8_iwdt_get_counter(&counter));
    hal.direct.ra8_iwdt_refresh_deferred();
    try std.testing.expectEqual(err.ok, hal.direct.ra8_iwdt_clear_status());
}

// NULL counter pointer rejected by `ra8_iwdt_get_counter`.
test "iwdt_demo: NULL counter pointer rejected" {
    resetWorld();
    _ = hal.direct.ra8_iwdt_init();
    try std.testing.expect(hal.direct.ra8_iwdt_get_counter(null) != err.ok);
}

// Window-membership predicate -- MC/DC for `counter >= window_low && counter <= window_high`.
test "iwdt_demo: window predicate MC/DC" {
    resetWorld();
    try std.testing.expect(inWindow(test_iwdt_inside));
    try std.testing.expect(!inWindow(test_iwdt_below));
    try std.testing.expect(!inWindow(test_iwdt_above));
}
