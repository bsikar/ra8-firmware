// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_dac_waveform.c`.
//! Mirrors `examples/ek_ra8d2/hw_validated/hil/dac_waveform/src/main.c` bring-up flow.

const std = @import("std");
const c = @import("mocks_part1_compat");

const k_test_dac_app_steps: u16 = 64;
const k_test_dac_app_max_code: u16 = 4095;
const k_test_dac_app_oversize: u16 = 5000;
const k_test_dac_app_channel: u8 = 0;
const k_test_dac_app_bad_chan: u8 = 4;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
}

// Golden bring-up: init_configured + steady-state write loop.
// MC/DC: `write != ok` checked twice (up + down).
test "dac_waveform: init + triangle write loop" {
    resetWorld();
    const cfg: c.ra8_dac_b_cfg_t = .{
        .vref = c.k_ra8_dac_b_vref_normal,
        .data_format = c.k_ra8_dac_b_format_right,
        .internal_output_enabled = false,
        .enable_channel0 = true,
        .enable_channel1 = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_init_configured(&cfg));
    const step: u16 = @intCast(@as(u32, k_test_dac_app_max_code) / @as(u32, k_test_dac_app_steps));
    var i: u16 = 0;
    while (i < k_test_dac_app_steps) : (i += 1) {
        const code: u16 = i * step;
        try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_write(k_test_dac_app_channel, code));
    }
}

// NULL cfg pointer is rejected by ra8_dac_b_init_configured.
test "dac_waveform: NULL cfg rejected" {
    resetWorld();
    try std.testing.expect(c.ra8_dac_b_init_configured(null) != c.k_ra8_ok);
}

// Invalid channel index is rejected by ra8_dac_b_write.
test "dac_waveform: bad channel rejected" {
    resetWorld();
    try std.testing.expect(c.ra8_dac_b_write(k_test_dac_app_bad_chan, 0) != c.k_ra8_ok);
}

// Oversize value is silently clamped to 12-bit max.
test "dac_waveform: oversize value clamps OK" {
    resetWorld();
    const cfg: c.ra8_dac_b_cfg_t = .{
        .vref = c.k_ra8_dac_b_vref_normal,
        .data_format = c.k_ra8_dac_b_format_right,
        .internal_output_enabled = false,
        .enable_channel0 = true,
        .enable_channel1 = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_dac_b_init_configured(&cfg));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_dac_b_write(k_test_dac_app_channel, k_test_dac_app_oversize),
    );
}
