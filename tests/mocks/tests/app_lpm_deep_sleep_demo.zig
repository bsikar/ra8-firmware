// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: LPM init + Deep-Sleep entry round-trip.
//! Mirrors examples/ek_ra8d2/lpm_deep_sleep_demo/src/main.

const std = @import("std");
const c = @import("mocks_part1_api");

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
}

fn makeDemoCfg() c.Ra8LpmConfig {
    var cfg: c.Ra8LpmConfig = .{};
    cfg.io_port_keep = false;
    cfg.opa_bus_keep = true;
    cfg.sscr_fast_return = false;
    cfg.dcdc_softstart = c.ra8_lpm_dcssmode_128us;
    cfg.sscr_low_power = c.ra8_lpm_ss2lp_default;
    return cfg;
}

fn assertPrc1Locked() !void {
    const prcr = c.ra8_lpm_sysc_reg16(c.ra8_lpm_prcr_off).*;
    try std.testing.expect((prcr & @as(u16, @intCast(c.ra8_lpm_prcr_prc1_msk))) == 0);
}

test "lpm_deep_sleep_demo: init ok" {
    resetWorld();
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(c.ok, c.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(c.ok, c.ra8_lpm_init(&cfg));
    try std.testing.expectEqual(c.ok, c.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
}

test "lpm_deep_sleep_demo: NULL cfg rejected" {
    resetWorld();
    try std.testing.expectEqual(c.null_ptr, c.ra8_lpm_init(null));
}

test "lpm_deep_sleep_demo: enter Deep Sleep ok" {
    resetWorld();
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(c.ok, c.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(c.ok, c.ra8_lpm_init(&cfg));
    try std.testing.expectEqual(c.ok, c.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
    try std.testing.expectEqual(c.ok, c.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(c.ok, c.ra8_lpm_enter_sleep(c.ra8_sleep_mode_deep_sleep));
    try std.testing.expectEqual(c.ok, c.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
    try std.testing.expectEqual(@as(u8, 0), c.ra8_lpm_sysc_reg8(c.ra8_lpm_lpscr_off).*);
}

test "lpm_deep_sleep_demo: get_status ok after wake" {
    resetWorld();
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(c.ok, c.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(c.ok, c.ra8_lpm_init(&cfg));
    try std.testing.expectEqual(c.ok, c.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
    try std.testing.expectEqual(c.ok, c.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(c.ok, c.ra8_lpm_enter_sleep(c.ra8_sleep_mode_deep_sleep));
    try std.testing.expectEqual(c.ok, c.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
    var status: u32 = 0;
    try std.testing.expectEqual(c.ok, c.ra8_lpm_get_status(&status));
}
