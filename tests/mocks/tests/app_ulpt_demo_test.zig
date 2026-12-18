// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: ULPT 1 Hz wake demo bring-up.

const std = @import("std");
const c = @import("mocks_part2_compat");

const k_test_ulpt_app_period: u32 = 0x8000;
const k_test_ulpt_app_period_2: u32 = 0x4000;
const k_test_ulpt_app_channel: u8 = 0;
const k_test_ulpt_app_bad: u8 = 8;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    _ = c.ra8_ulpt_init();
}

// MC/DC: Decision `ra8_ulpt_start != ok` (golden vector).
test "ulpt_demo: arm + status + stop + re-arm" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ulpt_start(k_test_ulpt_app_channel, k_test_ulpt_app_period));
    var status: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ulpt_get_status(k_test_ulpt_app_channel, &status));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ulpt_stop(k_test_ulpt_app_channel));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ulpt_start(k_test_ulpt_app_channel, k_test_ulpt_app_period_2));
}

// MC/DC: Decision `channel < k_ra8_ulpt_max_channel` (out-of-range vector).
test "ulpt_demo: bad channel rejected" {
    resetWorld();
    try std.testing.expect(c.ra8_ulpt_start(k_test_ulpt_app_bad, 0) != c.k_ra8_ok);
}

// MC/DC: Decision `out_mask == nullptr` (NULL vector).
test "ulpt_demo: status NULL rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_ulpt_start(k_test_ulpt_app_channel, k_test_ulpt_app_period));
    try std.testing.expect(c.ra8_ulpt_get_status(k_test_ulpt_app_channel, null) != c.k_ra8_ok);
}
