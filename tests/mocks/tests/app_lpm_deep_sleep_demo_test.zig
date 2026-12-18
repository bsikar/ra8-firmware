// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: LPM init + Deep-Sleep entry round-trip.
//! Mirrors examples/ek_ra8d2/hw_validated/hil/lpm_deep_sleep_demo/src/main.c.

const std = @import("std");
const c = @import("mocks_part1_compat");

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
}

fn makeDemoCfg() c.ra8_lpm_config_t {
    var cfg = std.mem.zeroes(c.ra8_lpm_config_t);
    cfg.io_port_keep = false;
    cfg.opa_bus_keep = true;
    cfg.sscr_fast_return = false;
    cfg.dcdc_softstart = c.k_ra8_lpm_dcssmode_128us;
    cfg.sscr_low_power = c.k_ra8_lpm_ss2lp_default;
    return cfg;
}

fn assertPrc1Locked() !void {
    const prcr = c.ra8_lpm_sysc_reg16(c.k_ra8_lpm_prcr_off).*;
    try std.testing.expect((prcr & @as(u16, @intCast(c.k_ra8_lpm_prcr_prc1_msk))) == 0);
}

test "lpm_deep_sleep_demo: init ok" {
    resetWorld();
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
}

test "lpm_deep_sleep_demo: NULL cfg rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_lpm_init(null));
}

test "lpm_deep_sleep_demo: enter Deep Sleep ok" {
    resetWorld();
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_enter_sleep(c.k_ra8_sleep_mode_deep_sleep));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
    try std.testing.expectEqual(@as(u8, 0), c.ra8_lpm_sysc_reg8(c.k_ra8_lpm_lpscr_off).*);
}

test "lpm_deep_sleep_demo: get_status ok after wake" {
    resetWorld();
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_enter_sleep(c.k_ra8_sleep_mode_deep_sleep));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
    var status: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_get_status(&status));
}
