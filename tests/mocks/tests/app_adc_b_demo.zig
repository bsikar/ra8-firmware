// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_adc_b_demo`.
//! Mirrors `examples/ek_ra8d2/adc_b_demo/src/main` bring-up.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const defs = @import("mock_test_defs.zig");

const test_adc_b_channel: u8 = 0;
const test_adc_b_channel_oor: u8 = 200;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
}

fn makeCfg() defs.Ra8AdcCfg {
    return .{
        .resolution = defs.ra8_adc_res_12bit,
        .trigger = defs.ra8_adc_trig_software,
        .right_aligned = true,
        .scan_mode = false,
    };
}

// Golden bring-up: configure + read a channel.
// MC/DC: `ra8_adc_init_configured != ok` (1 condition x 2 vectors -- golden + null cfg below).
test "adc_b_demo: configure + read channel" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.direct.ra8_adc_init_configured(&cfg));
    var raw: u16 = 0;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_adc_read_channel(test_adc_b_channel, &raw));
}

// NULL cfg rejected by `ra8_adc_init_configured`.
// MC/DC: `cfg == NULL` (1 condition x 2 vectors -- non-NULL above + NULL here).
test "adc_b_demo: NULL cfg rejected" {
    resetWorld();
    try std.testing.expect(hal.direct.ra8_adc_init_configured(null) != err.ok);
}

// NULL `out_raw` rejected by `ra8_adc_read_channel`.
// MC/DC: `out_raw == NULL` (1 condition x 2 vectors -- non-NULL above + NULL here).
test "adc_b_demo: NULL out_raw rejected" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.direct.ra8_adc_init_configured(&cfg));
    try std.testing.expect(hal.abi.ra8_adc_read_channel(test_adc_b_channel, null) != err.ok);
}

// Out-of-range channel rejected by `ra8_adc_read_channel`.
// MC/DC: `channel < k_ra8_adc_max_channel` (1 condition x 2 vectors -- in-range + OOR).
test "adc_b_demo: bad channel rejected" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expectEqual(err.ok, hal.direct.ra8_adc_init_configured(&cfg));
    var raw: u16 = 0;
    try std.testing.expect(hal.abi.ra8_adc_read_channel(test_adc_b_channel_oor, &raw) != err.ok);
}
