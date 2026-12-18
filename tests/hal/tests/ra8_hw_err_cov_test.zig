//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage and behaviour tests for the bounded-wait primitives (`ra8_soc.hw_err`).
//! and the host MMIO fault seam (ra8_fake_mmio.c).

const std = @import("std");
const c = @import("hal_part1_compat");

const k_test_mask32: u32 = 0x00000040;
const k_test_mask8: u8 = 0x08;
const k_test_satisfy_n: u32 = 3;
const k_test_budget: u32 = 0x100;
const k_test_overflow_regs: usize = c.k_ra8_fake_mmio_max_faults + 1;

test "ra8_hw_wait_flag_* reject NULL register" {
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_hw_wait_flag_set8(null, k_test_mask8, k_test_budget));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_hw_wait_flag_clear8(null, k_test_mask8, k_test_budget));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_hw_wait_flag_set32(null, k_test_mask32, k_test_budget));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_hw_wait_flag_clear32(null, k_test_mask32, k_test_budget));
}

test "ra8_hw_wait_flag_* succeed on first poll when no fault is armed" {
    c.ra8_fake_mmio_reset();

    var r32: u32 = k_test_mask32;
    var r8: u8 = k_test_mask8;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_hw_wait_flag_set32(&r32, k_test_mask32, k_test_budget));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_hw_wait_flag_set8(&r8, k_test_mask8, k_test_budget));

    var c32: u32 = 0;
    var c8: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_hw_wait_flag_clear32(&c32, k_test_mask32, k_test_budget));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_hw_wait_flag_clear8(&c8, k_test_mask8, k_test_budget));

    var never32: u32 = 0;
    var never8: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_hw_wait_flag_set32(&never32, k_test_mask32, k_test_budget));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_hw_wait_flag_set8(&never8, k_test_mask8, k_test_budget));

    var stuck32: u32 = k_test_mask32;
    var stuck8: u8 = k_test_mask8;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_hw_wait_flag_clear32(&stuck32, k_test_mask32, k_test_budget));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_hw_wait_flag_clear8(&stuck8, k_test_mask8, k_test_budget));
}

test "ra8_fake_mmio_fail_wait forces timeout regardless of RAM" {
    c.ra8_fake_mmio_reset();

    var r32: u32 = k_test_mask32;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&r32));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_hw_wait_flag_set32(&r32, k_test_mask32, k_test_budget));

    var c8: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&c8));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_hw_wait_flag_clear8(&c8, k_test_mask8, k_test_budget));
}

test "ra8_fake_mmio_satisfy_after asserts the flag mid-wait" {
    c.ra8_fake_mmio_reset();

    var r32: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(&r32, k_test_satisfy_n));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_hw_wait_flag_set32(&r32, k_test_mask32, k_test_budget));

    var r8: u8 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(&r8, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_hw_wait_flag_set8(&r8, k_test_mask8, k_test_budget));
}

test "ra8_fake_mmio arm functions validate inputs + table capacity" {
    c.ra8_fake_mmio_reset();

    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fake_mmio_fail_wait(null));
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_fake_mmio_satisfy_after(null, k_test_satisfy_n));

    var regs: [k_test_overflow_regs]u32 = @splat(0);
    for (0..c.k_ra8_fake_mmio_max_faults) |i| {
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&regs[i]));
    }
    try std.testing.expectEqual(
        c.k_ra8_err_no_mem,
        c.ra8_fake_mmio_fail_wait(&regs[c.k_ra8_fake_mmio_max_faults]),
    );
    c.ra8_fake_mmio_reset();
}

test "ra8_fake_mmio reset restores transparency; re-arm updates in place" {
    c.ra8_fake_mmio_reset();

    var r32: u32 = k_test_mask32;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&r32));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_hw_wait_flag_set32(&r32, k_test_mask32, k_test_budget));
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_hw_wait_flag_set32(&r32, k_test_mask32, k_test_budget));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(&r32, 0));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&r32));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_hw_wait_flag_set32(&r32, k_test_mask32, k_test_budget));
    c.ra8_fake_mmio_reset();
}

test "ra8_fake_mmio_wait_eval succeeds for an un-armed register" {
    c.ra8_fake_mmio_reset();
    try std.testing.expect(c.ra8_fake_mmio_wait_eval(null, 0, true));
    try std.testing.expect(c.ra8_fake_mmio_wait_eval(null, 0, false));

    var r32: u32 = 0;
    try std.testing.expect(c.ra8_fake_mmio_wait_eval(&r32, 0, true));
    try std.testing.expect(c.ra8_fake_mmio_wait_eval(&r32, 0, false));
}
