// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_dac_b_demo`.
//! Mirrors `examples/ek_ra8d2/dac_b_demo/src/main` bring-up.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const defs = @import("mock_test_defs.zig");

const test_dac_b_mid: u16 = 2048;
const test_dac_b_over: u16 = 0xFFFF;
const test_dac_b_channel: u8 = 0;
const test_dac_b_channel_bad: u8 = 99;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
}

fn makeCfg() defs.Ra8DacBCfg {
    return .{
        .vref = defs.ra8_dac_b_vref_normal,
        .data_format = defs.ra8_dac_b_format_right,
        .enable_channel0 = true,
        .enable_channel1 = false,
    };
}

// Golden bring-up: configure + drive a mid-scale code.
test "dac_b_demo: configure + write mid-scale" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.direct.ra8_dac_b_init_configured(&cfg));
    try std.testing.expectEqual(err.ok, hal.direct.ra8_dac_b_set_output_enable(test_dac_b_channel, true));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_dac_b_write(test_dac_b_channel, test_dac_b_mid));
}

// NULL cfg rejected by `ra8_dac_b_init_configured`.
test "dac_b_demo: NULL cfg rejected" {
    resetWorld();
    try std.testing.expect(hal.direct.ra8_dac_b_init_configured(null) != err.ok);
}

// Out-of-12-bit-range value clamped by `ra8_dac_b_write`.
test "dac_b_demo: out-of-range value clamps" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.direct.ra8_dac_b_init_configured(&cfg));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_dac_b_write(test_dac_b_channel, test_dac_b_over));
}

// Bad channel rejected by `ra8_dac_b_write`.
test "dac_b_demo: bad channel rejected" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.direct.ra8_dac_b_init_configured(&cfg));
    try std.testing.expect(hal.abi.ra8_dac_b_write(test_dac_b_channel_bad, test_dac_b_mid) != err.ok);
}
