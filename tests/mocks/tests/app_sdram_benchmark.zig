// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: SDRAM init + mbps helper bench math.

const std = @import("std");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const fw_core = @import("fw_core");

const ms_per_second: u32 = 1000;
const test_sdram_app_block_bytes: u32 = 65536;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    fw_core.pin_validator.reset();
}

fn appMbps(bytes: u32, ms: u32) u32 {
    const ms_clamped: u32 = if (ms == 0) 1 else ms;
    return bytes / (ms_clamped * ms_per_second);
}

// MC/DC: Decision `ra8_sdramc_init != ok` (ok vector).
test "sdram_benchmark: init ok" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_sdramc_init());
}

// MC/DC: Decision `out_enabled == nullptr` (NULL vector).
test "sdram_benchmark: get_status NULL rejected" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_sdramc_init());
    try std.testing.expect(hal.direct.ra8_sdramc_get_status(null) != err.ok);
}

// MC/DC: Decision `out_enabled == nullptr` (non-NULL vector).
test "sdram_benchmark: get_status ok" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_sdramc_init());
    var enabled: u8 = 0;
    try std.testing.expectEqual(err.ok, hal.direct.ra8_sdramc_get_status(&enabled));
}

// MC/DC: Decision `ms == 0` (clamped + non-zero vectors).
test "sdram_benchmark: mbps clamps ms==0" {
    try std.testing.expectEqual(@as(u32, 65), appMbps(test_sdram_app_block_bytes, 0));
    try std.testing.expectEqual(@as(u32, 6), appMbps(test_sdram_app_block_bytes, 10));
}
