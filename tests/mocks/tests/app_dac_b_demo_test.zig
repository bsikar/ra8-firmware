// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_dac_b_demo.c`.
//! Mirrors `examples/ek_ra8d2/hw_validated/hil/dac_b_demo/src/main.c` bring-up.

const std = @import("std");
const c = @import("mocks_part1_compat");

const k_test_dac_b_mid: u16 = 2048;
const k_test_dac_b_over: u16 = 0xFFFF;
const k_test_dac_b_channel: u8 = 0;
const k_test_dac_b_channel_bad: u8 = 99;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
}

fn makeCfg() c.ra8_dac_b_cfg_t {
    return .{
        .vref = c.k_ra8_dac_b_vref_normal,
        .data_format = c.k_ra8_dac_b_format_right,
        .enable_channel0 = true,
        .enable_channel1 = false,
    };
}

// Golden bring-up: configure + drive a mid-scale code.
test "dac_b_demo: configure + write mid-scale" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_init_configured(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_set_output_enable(k_test_dac_b_channel, true));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_write(k_test_dac_b_channel, k_test_dac_b_mid));
}

// NULL cfg rejected by `ra8_dac_b_init_configured`.
test "dac_b_demo: NULL cfg rejected" {
    resetWorld();
    try std.testing.expect(c.ra8_dac_b_init_configured(null) != c.k_ra8_ok);
}

// Out-of-12-bit-range value clamped by `ra8_dac_b_write`.
test "dac_b_demo: out-of-range value clamps" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_init_configured(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_write(k_test_dac_b_channel, k_test_dac_b_over));
}

// Bad channel rejected by `ra8_dac_b_write`.
test "dac_b_demo: bad channel rejected" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_init_configured(&cfg));
    try std.testing.expect(c.ra8_dac_b_write(k_test_dac_b_channel_bad, k_test_dac_b_mid) != c.k_ra8_ok);
}
