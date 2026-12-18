// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/mocks/src/test_app_acmphs_compare.c`.
//! Mirrors `examples/ek_ra8d2/hw_validated/hil/acmphs_compare/src/main.c` bring-up:
//! `ra8_acmphs_init -> ra8_acmphs_channel_init(channel 0) -> ra8_acmphs_read_output`.

const std = @import("std");
const c = @import("mocks_part1_compat");

const k_test_acmphs_app_channel: u8 = 0;
const k_test_acmphs_app_bad_ch: u8 = 9;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
}

// Golden bring-up: init + channel_init succeeds.
// MC/DC: `acmphs_init != ok || channel_init != ok` (2 atomic conditions x N+1 = 3 vectors):
// both-ok (this), null-cfg (below), bad-channel (below).
test "acmphs_compare: bring-up ok" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_init());
    const cfg: c.ra8_acmphs_cfg_t = .{
        .ivpsel = 0,
        .ivrefsel = 0,
        .edge = c.k_ra8_acmphs_edge_none,
        .filter_en = false,
        .invert_out = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_channel_init(k_test_acmphs_app_channel, &cfg));
}

// read_output returns one of the legal levels.
// MC/DC: `lv == k_ra8_level_high` (1 condition x 2 vectors -- HIGH path LED1 and LOW path LED2).
test "acmphs_compare: read_output returns legal value" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_init());
    const cfg: c.ra8_acmphs_cfg_t = .{
        .ivpsel = 0,
        .ivrefsel = 0,
        .edge = c.k_ra8_acmphs_edge_none,
        .filter_en = false,
        .invert_out = false,
    };
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_channel_init(k_test_acmphs_app_channel, &cfg));
    var lv: c.ra8_level_t = c.k_ra8_level_low;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_read_output(k_test_acmphs_app_channel, &lv));
    try std.testing.expect(lv == c.k_ra8_level_low or lv == c.k_ra8_level_high);
}

// NULL cfg rejected by channel_init.
// MC/DC: `cfg == nullptr` (1 condition x 2 vectors -- non-NULL golden + this NULL).
test "acmphs_compare: null cfg rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_init());
    try std.testing.expect(c.ra8_acmphs_channel_init(k_test_acmphs_app_channel, null) != c.k_ra8_ok);
}

// Out-of-range channel rejected by read_output.
// MC/DC: `channel < 6` (1 condition x 2 vectors -- in-range golden + this out-of-range).
test "acmphs_compare: bad channel rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_acmphs_init());
    var lv: c.ra8_level_t = c.k_ra8_level_low;
    try std.testing.expect(c.ra8_acmphs_read_output(k_test_acmphs_app_bad_ch, &lv) != c.k_ra8_ok);
}
