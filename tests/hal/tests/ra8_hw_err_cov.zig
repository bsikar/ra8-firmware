//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage and behaviour tests for the bounded-wait primitives (`ra8_regs.hw_err`).
//! and the host MMIO fault seam (ra8_fake_mmio).

const std = @import("std");
const fw_core = @import("fw_core");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");

const test_mask32: u32 = 0x00000040;
const test_mask8: u8 = 0x08;
const test_satisfy_n: u32 = 3;
const test_budget: u32 = 0x100;
const test_overflow_regs: usize = mocks.ra8_fake_mmio_max_faults + 1;

test "ra8_hw_wait_flag_* reject NULL register" {
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.null_ptr, ht.ra8_hw_wait_flag_set8(null, test_mask8, test_budget));
    try std.testing.expectEqual(fw_core.err.null_ptr, ht.ra8_hw_wait_flag_clear8(null, test_mask8, test_budget));
    try std.testing.expectEqual(fw_core.err.null_ptr, ht.ra8_hw_wait_flag_set32(null, test_mask32, test_budget));
    try std.testing.expectEqual(fw_core.err.null_ptr, ht.ra8_hw_wait_flag_clear32(null, test_mask32, test_budget));
}

test "ra8_hw_wait_flag_* succeed on first poll when no fault is armed" {
    mocks.ra8_fake_mmio_reset();

    var r32: u32 = test_mask32;
    var r8: u8 = test_mask8;
    try std.testing.expectEqual(fw_core.err.ok, ht.ra8_hw_wait_flag_set32(&r32, test_mask32, test_budget));
    try std.testing.expectEqual(fw_core.err.ok, ht.ra8_hw_wait_flag_set8(&r8, test_mask8, test_budget));

    var c32: u32 = 0;
    var c8: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, ht.ra8_hw_wait_flag_clear32(&c32, test_mask32, test_budget));
    try std.testing.expectEqual(fw_core.err.ok, ht.ra8_hw_wait_flag_clear8(&c8, test_mask8, test_budget));

    var never32: u32 = 0;
    var never8: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, ht.ra8_hw_wait_flag_set32(&never32, test_mask32, test_budget));
    try std.testing.expectEqual(fw_core.err.ok, ht.ra8_hw_wait_flag_set8(&never8, test_mask8, test_budget));

    var stuck32: u32 = test_mask32;
    var stuck8: u8 = test_mask8;
    try std.testing.expectEqual(fw_core.err.ok, ht.ra8_hw_wait_flag_clear32(&stuck32, test_mask32, test_budget));
    try std.testing.expectEqual(fw_core.err.ok, ht.ra8_hw_wait_flag_clear8(&stuck8, test_mask8, test_budget));
}

test "ra8_fake_mmio_fail_wait forces timeout regardless of RAM" {
    mocks.ra8_fake_mmio_reset();

    var r32: u32 = test_mask32;
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&r32));
    try std.testing.expectEqual(fw_core.err.hw_timeout, ht.ra8_hw_wait_flag_set32(&r32, test_mask32, test_budget));

    var c8: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&c8));
    try std.testing.expectEqual(fw_core.err.hw_timeout, ht.ra8_hw_wait_flag_clear8(&c8, test_mask8, test_budget));
}

test "ra8_fake_mmio_satisfy_after asserts the flag mid-wait" {
    mocks.ra8_fake_mmio_reset();

    var r32: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&r32, test_satisfy_n));
    try std.testing.expectEqual(fw_core.err.ok, ht.ra8_hw_wait_flag_set32(&r32, test_mask32, test_budget));

    var r8: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&r8, 0));
    try std.testing.expectEqual(fw_core.err.ok, ht.ra8_hw_wait_flag_set8(&r8, test_mask8, test_budget));
}

test "ra8_fake_mmio arm functions validate inputs + table capacity" {
    mocks.ra8_fake_mmio_reset();

    try std.testing.expectEqual(fw_core.err.null_ptr, mocks.ra8_fake_mmio_fail_wait(null));
    try std.testing.expectEqual(fw_core.err.null_ptr, mocks.ra8_fake_mmio_satisfy_after(null, test_satisfy_n));

    var regs: [test_overflow_regs]u32 = @splat(0);
    for (0..mocks.ra8_fake_mmio_max_faults) |i| {
        try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&regs[i]));
    }
    try std.testing.expectEqual(
        fw_core.err.no_mem,
        mocks.ra8_fake_mmio_fail_wait(&regs[mocks.ra8_fake_mmio_max_faults]),
    );
    mocks.ra8_fake_mmio_reset();
}

test "ra8_fake_mmio reset restores transparency; re-arm updates in place" {
    mocks.ra8_fake_mmio_reset();

    var r32: u32 = test_mask32;
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&r32));
    try std.testing.expectEqual(fw_core.err.hw_timeout, ht.ra8_hw_wait_flag_set32(&r32, test_mask32, test_budget));
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(fw_core.err.ok, ht.ra8_hw_wait_flag_set32(&r32, test_mask32, test_budget));

    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_satisfy_after(&r32, 0));
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&r32));
    try std.testing.expectEqual(fw_core.err.hw_timeout, ht.ra8_hw_wait_flag_set32(&r32, test_mask32, test_budget));
    mocks.ra8_fake_mmio_reset();
}

test "ra8_fake_mmio_wait_eval succeeds for an un-armed register" {
    mocks.ra8_fake_mmio_reset();
    try std.testing.expect(mocks.fake_mmio.ra8_fake_mmio_wait_eval(null, 0, true));
    try std.testing.expect(mocks.fake_mmio.ra8_fake_mmio_wait_eval(null, 0, false));

    var r32: u32 = 0;
    try std.testing.expect(mocks.fake_mmio.ra8_fake_mmio_wait_eval(&r32, 0, true));
    try std.testing.expect(mocks.fake_mmio.ra8_fake_mmio_wait_eval(&r32, 0, false));
}
