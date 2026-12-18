// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/misc/src/test_ra8_dual_core_cov.c`.

const std = @import("std");
const c = @import("misc_part1_test_compat");

const k_dc_cov_dummy_entry: usize = 0x02080000;
const k_dc_cov_dummy_sp: usize = 0x22180000;

fn resetMmio() void {
    c.ra8_fake_mmap_reset();
}

// ORDERING IS CRITICAL: must be the first test so s_fake.actcsr == 0 (ACT=0).
test "ra8_dual_core_cov: is_running returns false before any release (ACT=0)" {
    resetMmio();
    try std.testing.expectEqual(false, c.ra8_cpu1_is_running());
}

test "ra8_dual_core_cov: release rejects NULL entry" {
    resetMmio();
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_cpu1_release(null, @ptrFromInt(k_dc_cov_dummy_sp)),
    );
}

test "ra8_dual_core_cov: release rejects mis-aligned entry" {
    resetMmio();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_cpu1_release(@ptrFromInt(k_dc_cov_dummy_entry + 1), @ptrFromInt(k_dc_cov_dummy_sp)),
    );
}

test "ra8_dual_core_cov: release rejects mis-aligned sp" {
    resetMmio();
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_cpu1_release(@ptrFromInt(k_dc_cov_dummy_entry), @ptrFromInt(k_dc_cov_dummy_sp + 1)),
    );
}

test "ra8_dual_core_cov: release with valid args -> is_running true" {
    resetMmio();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_cpu1_release(@ptrFromInt(k_dc_cov_dummy_entry), @ptrFromInt(k_dc_cov_dummy_sp)),
    );
    try std.testing.expectEqual(true, c.ra8_cpu1_is_running());
}

test "ra8_dual_core_cov: halt -> is_running false (active but stalled)" {
    resetMmio();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_cpu1_halt());
    try std.testing.expectEqual(false, c.ra8_cpu1_is_running());
}

test "ra8_dual_core_cov: release ACT-poll timeout" {
    resetMmio();
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(c.ra8_dual_core_test_actcsr_key()));
    try std.testing.expectEqual(
        c.k_ra8_err_timeout,
        c.ra8_cpu1_release(@ptrFromInt(k_dc_cov_dummy_entry), @ptrFromInt(k_dc_cov_dummy_sp)),
    );
    c.ra8_fake_mmio_reset();
}
