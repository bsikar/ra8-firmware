//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the bounded wait-flag primitives (`ra8_soc.hw_err`).

const std = @import("std");
const c = @import("hal_part1_compat");

const k_hw_probe_byte_top_bit: u8 = 0x80;
const k_hw_probe_byte: u8 = 0xAA;
const k_hw_probe_all_but_lsb: u32 = 0xFE;
const k_hw_probe_word_top_bit: u32 = 0x80000000;
const k_hw_probe_word_all_ones: u32 = 0xFFFFFFFF;

test "ra8_hw_wait_flag_set8: pre-set returns ok" {
    c.ra8_fake_mmio_reset();
    var r: u8 = k_hw_probe_byte_top_bit;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_hw_wait_flag_set8(&r, 0x80, c.k_ra8_hw_budget_short));
}

test "ra8_hw_wait_flag_set8: cleared register times out" {
    c.ra8_fake_mmio_reset();
    var r: u8 = 0x00;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&r));
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_hw_wait_flag_set8(&r, 0x80, c.k_ra8_hw_budget_short),
    );
}

test "ra8_hw_wait_flag_clear8: pre-clear returns ok" {
    c.ra8_fake_mmio_reset();
    var r: u8 = 0x00;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_hw_wait_flag_clear8(&r, 0xFF, c.k_ra8_hw_budget_short));
}

test "ra8_hw_wait_flag_clear8: stuck-set bit times out" {
    c.ra8_fake_mmio_reset();
    var r: u8 = k_hw_probe_byte;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&r));
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_hw_wait_flag_clear8(&r, 0x02, c.k_ra8_hw_budget_short),
    );
}

test "ra8_hw_wait_flag_set32: pre-set returns ok" {
    c.ra8_fake_mmio_reset();
    var r: u32 = k_hw_probe_word_top_bit;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_hw_wait_flag_set32(&r, 0x80000000, c.k_ra8_hw_budget_short),
    );
}

test "ra8_hw_wait_flag_set32: cleared register times out" {
    c.ra8_fake_mmio_reset();
    var r: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&r));
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_hw_wait_flag_set32(&r, 0x10, c.k_ra8_hw_budget_short),
    );
}

test "ra8_hw_wait_flag_clear32: pre-clear returns ok" {
    c.ra8_fake_mmio_reset();
    var r: u32 = k_hw_probe_all_but_lsb;
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_hw_wait_flag_clear32(&r, 0x01, c.k_ra8_hw_budget_short),
    );
}

test "ra8_hw_wait_flag_clear32: stuck-set bit times out" {
    c.ra8_fake_mmio_reset();
    var r: u32 = k_hw_probe_word_all_ones;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(&r));
    try std.testing.expectEqual(
        c.k_ra8_err_hw_timeout,
        c.ra8_hw_wait_flag_clear32(&r, 0xFF, c.k_ra8_hw_budget_short),
    );
}

test "ra8_hw_wait_flag_*: NULL register rejected" {
    c.ra8_fake_mmio_reset();
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_hw_wait_flag_set8(null, 0x80, c.k_ra8_hw_budget_short),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_hw_wait_flag_clear8(null, 0x80, c.k_ra8_hw_budget_short),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_hw_wait_flag_set32(null, 0x80000000, c.k_ra8_hw_budget_short),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_hw_wait_flag_clear32(null, 0x80000000, c.k_ra8_hw_budget_short),
    );
}

test "ra8_hw_wait_flag_*: zero budget times out without polling" {
    c.ra8_fake_mmio_reset();
    var r: u8 = k_hw_probe_byte_top_bit;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_hw_wait_flag_set8(&r, 0x80, 0));
}
