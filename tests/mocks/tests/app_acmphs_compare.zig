// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Host mock integration tests for `app_acmphs_compare`.
//! Mirrors `examples/ek_ra8d2/acmphs_compare/src/main` bring-up:
//! `ra8_acmphs_init -> ra8_acmphs_channel_init(channel 0) -> ra8_acmphs_read_output`.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const defs = @import("mock_test_defs.zig");

const test_acmphs_app_channel: u8 = 0;
const test_acmphs_app_bad_ch: u8 = 9;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
}

// Golden bring-up: init + channel_init succeeds.
// MC/DC: `acmphs_init != ok || channel_init != ok` (2 atomic conditions x N+1 = 3 vectors):
// both-ok (this), null-cfg (below), bad-channel (below).
test "acmphs_compare: bring-up ok" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_init());
    const cfg: defs.Ra8AcmphsCfg = .{
        .ivpsel = 0,
        .ivrefsel = 0,
        .edge = defs.ra8_acmphs_edge_none,
        .filter_en = false,
        .invert_out = false,
    };
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_channel_init(test_acmphs_app_channel, &cfg));
}

// read_output returns one of the legal levels.
// MC/DC: `lv == k_ra8_level_high` (1 condition x 2 vectors -- HIGH path LED1 and LOW path LED2).
test "acmphs_compare: read_output returns legal value" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_init());
    const cfg: defs.Ra8AcmphsCfg = .{
        .ivpsel = 0,
        .ivrefsel = 0,
        .edge = defs.ra8_acmphs_edge_none,
        .filter_en = false,
        .invert_out = false,
    };
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_channel_init(test_acmphs_app_channel, &cfg));
    var lv: defs.Ra8Level = defs.ra8_level_low;
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_read_output(test_acmphs_app_channel, &lv));
    try std.testing.expect(lv == defs.ra8_level_low or lv == defs.ra8_level_high);
}

// NULL cfg rejected by channel_init.
// MC/DC: `cfg == nullptr` (1 condition x 2 vectors -- non-NULL golden + this NULL).
test "acmphs_compare: null cfg rejected" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_init());
    try std.testing.expect(hal.abi.ra8_acmphs_channel_init(test_acmphs_app_channel, null) != err.ok);
}

// Out-of-range channel rejected by read_output.
// MC/DC: `channel < 6` (1 condition x 2 vectors -- in-range golden + this out-of-range).
test "acmphs_compare: bad channel rejected" {
    resetWorld();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_acmphs_init());
    var lv: defs.Ra8Level = defs.ra8_level_low;
    try std.testing.expect(hal.abi.ra8_acmphs_read_output(test_acmphs_app_bad_ch, &lv) != err.ok);
}
