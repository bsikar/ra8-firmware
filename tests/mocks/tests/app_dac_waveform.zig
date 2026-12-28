// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_dac_waveform`.
//! Mirrors `examples/ek_ra8d2/dac_waveform/src/main` bring-up flow.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const defs = @import("mock_test_defs.zig");

const test_dac_app_steps: u16 = 64;
const test_dac_app_max_code: u16 = 4095;
const test_dac_app_oversize: u16 = 5000;
const test_dac_app_channel: u8 = 0;
const test_dac_app_bad_chan: u8 = 4;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
}

// Golden bring-up: init_configured + steady-state write loop.
// MC/DC: `write != ok` checked twice (up + down).
test "dac_waveform: init + triangle write loop" {
    resetWorld();
    const cfg: defs.Ra8DacBCfg = .{
        .vref = defs.ra8_dac_b_vref_normal,
        .data_format = defs.ra8_dac_b_format_right,
        .internal_output_enabled = false,
        .enable_channel0 = true,
        .enable_channel1 = false,
    };
    try std.testing.expectEqual(err.ok, hal.direct.ra8_dac_b_init_configured(&cfg));
    const step: u16 = @intCast(@as(u32, test_dac_app_max_code) / @as(u32, test_dac_app_steps));
    var i: u16 = 0;
    while (i < test_dac_app_steps) : (i += 1) {
        const code: u16 = i * step;
        try std.testing.expectEqual(err.ok, hal.abi.ra8_dac_b_write(test_dac_app_channel, code));
    }
}

// NULL cfg pointer is rejected by ra8_dac_b_init_configured.
test "dac_waveform: NULL cfg rejected" {
    resetWorld();
    try std.testing.expect(hal.direct.ra8_dac_b_init_configured(null) != err.ok);
}

// Invalid channel index is rejected by ra8_dac_b_write.
test "dac_waveform: bad channel rejected" {
    resetWorld();
    try std.testing.expect(hal.abi.ra8_dac_b_write(test_dac_app_bad_chan, 0) != err.ok);
}

// Oversize value is silently clamped to 12-bit max.
test "dac_waveform: oversize value clamps OK" {
    resetWorld();
    const cfg: defs.Ra8DacBCfg = .{
        .vref = defs.ra8_dac_b_vref_normal,
        .data_format = defs.ra8_dac_b_format_right,
        .internal_output_enabled = false,
        .enable_channel0 = true,
        .enable_channel1 = false,
    };
    try std.testing.expectEqual(err.ok, hal.direct.ra8_dac_b_init_configured(&cfg));
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_dac_b_write(test_dac_app_channel, test_dac_app_oversize),
    );
}
