//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the bounded wait-flag primitives (`ra8_regs.hw_err`).

const std = @import("std");
const fw_core = @import("fw_core");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");

const hw_probe_byte_top_bit: u8 = 0x80;
const hw_probe_byte: u8 = 0xAA;
const hw_probe_all_but_lsb: u32 = 0xFE;
const hw_probe_word_top_bit: u32 = 0x80000000;
const hw_probe_word_all_ones: u32 = 0xFFFFFFFF;

test "ra8_hw_wait_flag_set8: pre-set returns ok" {
    mocks.ra8_fake_mmio_reset();
    var r: u8 = hw_probe_byte_top_bit;
    try std.testing.expectEqual(fw_core.err.ok, ht.ra8_hw_wait_flag_set8(&r, 0x80, ht.ra8_hw_budget_short));
}

test "ra8_hw_wait_flag_set8: cleared register times out" {
    mocks.ra8_fake_mmio_reset();
    var r: u8 = 0x00;
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&r));
    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        ht.ra8_hw_wait_flag_set8(&r, 0x80, ht.ra8_hw_budget_short),
    );
}

test "ra8_hw_wait_flag_clear8: pre-clear returns ok" {
    mocks.ra8_fake_mmio_reset();
    var r: u8 = 0x00;
    try std.testing.expectEqual(fw_core.err.ok, ht.ra8_hw_wait_flag_clear8(&r, 0xFF, ht.ra8_hw_budget_short));
}

test "ra8_hw_wait_flag_clear8: stuck-set bit times out" {
    mocks.ra8_fake_mmio_reset();
    var r: u8 = hw_probe_byte;
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&r));
    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        ht.ra8_hw_wait_flag_clear8(&r, 0x02, ht.ra8_hw_budget_short),
    );
}

test "ra8_hw_wait_flag_set32: pre-set returns ok" {
    mocks.ra8_fake_mmio_reset();
    var r: u32 = hw_probe_word_top_bit;
    try std.testing.expectEqual(
        fw_core.err.ok,
        ht.ra8_hw_wait_flag_set32(&r, 0x80000000, ht.ra8_hw_budget_short),
    );
}

test "ra8_hw_wait_flag_set32: cleared register times out" {
    mocks.ra8_fake_mmio_reset();
    var r: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&r));
    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        ht.ra8_hw_wait_flag_set32(&r, 0x10, ht.ra8_hw_budget_short),
    );
}

test "ra8_hw_wait_flag_clear32: pre-clear returns ok" {
    mocks.ra8_fake_mmio_reset();
    var r: u32 = hw_probe_all_but_lsb;
    try std.testing.expectEqual(
        fw_core.err.ok,
        ht.ra8_hw_wait_flag_clear32(&r, 0x01, ht.ra8_hw_budget_short),
    );
}

test "ra8_hw_wait_flag_clear32: stuck-set bit times out" {
    mocks.ra8_fake_mmio_reset();
    var r: u32 = hw_probe_word_all_ones;
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(&r));
    try std.testing.expectEqual(
        fw_core.err.hw_timeout,
        ht.ra8_hw_wait_flag_clear32(&r, 0xFF, ht.ra8_hw_budget_short),
    );
}

test "ra8_hw_wait_flag_*: NULL register rejected" {
    mocks.ra8_fake_mmio_reset();
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        ht.ra8_hw_wait_flag_set8(null, 0x80, ht.ra8_hw_budget_short),
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        ht.ra8_hw_wait_flag_clear8(null, 0x80, ht.ra8_hw_budget_short),
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        ht.ra8_hw_wait_flag_set32(null, 0x80000000, ht.ra8_hw_budget_short),
    );
    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        ht.ra8_hw_wait_flag_clear32(null, 0x80000000, ht.ra8_hw_budget_short),
    );
}

test "ra8_hw_wait_flag_*: zero budget times out without polling" {
    mocks.ra8_fake_mmio_reset();
    var r: u8 = hw_probe_byte_top_bit;
    try std.testing.expectEqual(fw_core.err.hw_timeout, ht.ra8_hw_wait_flag_set8(&r, 0x80, 0));
}
