// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_adc_b_demo.c`.
//! Mirrors `examples/ek_ra8d2/hw_validated/hil/adc_b_demo/src/main.c` bring-up.

const std = @import("std");
const c = @import("mocks_part1_compat");

const k_test_adc_b_channel: u8 = 0;
const k_test_adc_b_channel_oor: u8 = 200;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
}

fn makeCfg() c.ra8_adc_cfg_t {
    return .{
        .resolution = c.k_ra8_adc_res_12bit,
        .trigger = c.k_ra8_adc_trig_software,
        .right_aligned = true,
        .scan_mode = false,
    };
}

// Golden bring-up: configure + read a channel.
// MC/DC: `ra8_adc_init_configured != ok` (1 condition x 2 vectors -- golden + null cfg below).
test "adc_b_demo: configure + read channel" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_adc_init_configured(&cfg));
    var raw: u16 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_adc_read_channel(k_test_adc_b_channel, &raw));
}

// NULL cfg rejected by `ra8_adc_init_configured`.
// MC/DC: `cfg == NULL` (1 condition x 2 vectors -- non-NULL above + NULL here).
test "adc_b_demo: NULL cfg rejected" {
    resetWorld();
    try std.testing.expect(c.ra8_adc_init_configured(null) != c.k_ra8_ok);
}

// NULL `out_raw` rejected by `ra8_adc_read_channel`.
// MC/DC: `out_raw == NULL` (1 condition x 2 vectors -- non-NULL above + NULL here).
test "adc_b_demo: NULL out_raw rejected" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_adc_init_configured(&cfg));
    try std.testing.expect(c.ra8_adc_read_channel(k_test_adc_b_channel, null) != c.k_ra8_ok);
}

// Out-of-range channel rejected by `ra8_adc_read_channel`.
// MC/DC: `channel < k_ra8_adc_max_channel` (1 condition x 2 vectors -- in-range + OOR).
test "adc_b_demo: bad channel rejected" {
    resetWorld();
    const cfg = makeCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_adc_init_configured(&cfg));
    var raw: u16 = 0;
    try std.testing.expect(c.ra8_adc_read_channel(k_test_adc_b_channel_oor, &raw) != c.k_ra8_ok);
}
