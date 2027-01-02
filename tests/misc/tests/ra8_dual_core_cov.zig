// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_dual_core_cov`.

const std = @import("std");
const err = @import("fw_core").err;
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");

const dc_cov_dummy_entry: usize = 0x02080000;
const dc_cov_dummy_sp: usize = 0x22180000;

fn resetMmio() void {
    mocks.ra8_fake_mmap_reset();
}

// ORDERING IS CRITICAL: must be the first test so s_fake.actcsr == 0 (ACT=0).
test "ra8_dual_core_cov: is_running returns false before any release (ACT=0)" {
    resetMmio();
    try std.testing.expectEqual(false, hal.dual_core.isRunning());
}

test "ra8_dual_core_cov: release rejects NULL entry" {
    resetMmio();
    try std.testing.expectEqual(
        err.null_ptr,
        hal.dual_core.release(null, @ptrFromInt(dc_cov_dummy_sp)),
    );
}

test "ra8_dual_core_cov: release rejects mis-aligned entry" {
    resetMmio();
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.dual_core.release(@ptrFromInt(dc_cov_dummy_entry + 1), @ptrFromInt(dc_cov_dummy_sp)),
    );
}

test "ra8_dual_core_cov: release rejects mis-aligned sp" {
    resetMmio();
    try std.testing.expectEqual(
        err.invalid_arg,
        hal.dual_core.release(@ptrFromInt(dc_cov_dummy_entry), @ptrFromInt(dc_cov_dummy_sp + 1)),
    );
}

test "ra8_dual_core_cov: release with valid args -> is_running true" {
    resetMmio();
    try std.testing.expectEqual(
        err.ok,
        hal.dual_core.release(@ptrFromInt(dc_cov_dummy_entry), @ptrFromInt(dc_cov_dummy_sp)),
    );
    try std.testing.expectEqual(true, hal.dual_core.isRunning());
}

test "ra8_dual_core_cov: halt -> is_running false (active but stalled)" {
    resetMmio();
    try std.testing.expectEqual(err.ok, hal.dual_core.halt());
    try std.testing.expectEqual(false, hal.dual_core.isRunning());
}

test "ra8_dual_core_cov: release ACT-poll timeout" {
    resetMmio();
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(err.ok, mocks.ra8_fake_mmio_fail_wait(hal.dual_core.actcsrTestKey()));
    try std.testing.expectEqual(
        err.timeout,
        hal.dual_core.release(@ptrFromInt(dc_cov_dummy_entry), @ptrFromInt(dc_cov_dummy_sp)),
    );
    mocks.ra8_fake_mmio_reset();
}
