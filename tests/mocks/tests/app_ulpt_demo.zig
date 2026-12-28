// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: ULPT 1 Hz wake demo bring-up.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");

const test_ulpt_app_period: u32 = 0x8000;
const test_ulpt_app_period_2: u32 = 0x4000;
const test_ulpt_app_channel: u8 = 0;
const test_ulpt_app_bad: u8 = 8;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    _ = hal.abi.ra8_ulpt_init();
}

// MC/DC: Decision `ra8_ulpt_start != ok` (golden vector).
test "ulpt_demo: arm + status + stop + re-arm" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ulpt_start(test_ulpt_app_channel, test_ulpt_app_period));
    var status: u8 = 0;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ulpt_get_status(test_ulpt_app_channel, &status));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ulpt_stop(test_ulpt_app_channel));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ulpt_start(test_ulpt_app_channel, test_ulpt_app_period_2));
}

// MC/DC: Decision `channel < k_ra8_ulpt_max_channel` (out-of-range vector).
test "ulpt_demo: bad channel rejected" {
    resetWorld();
    try std.testing.expect(hal.abi.ra8_ulpt_start(test_ulpt_app_bad, 0) != err.ok);
}

// MC/DC: Decision `out_mask == nullptr` (NULL vector).
test "ulpt_demo: status NULL rejected" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_ulpt_start(test_ulpt_app_channel, test_ulpt_app_period));
    try std.testing.expect(hal.abi.ra8_ulpt_get_status(test_ulpt_app_channel, null) != err.ok);
}
