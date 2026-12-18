// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: LPM init + WUPEN0.RTCALM arm + Software Standby entry.
//! Mirrors examples/ek_ra8d2/hil_needs_revalidation/lpm_software_standby_demo/src/main.c.

const std = @import("std");
const c = @import("mocks_part2_compat");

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

test "lpm_software_standby_demo: init ok" {
    resetWorld();
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
}

test "lpm_software_standby_demo: NULL cfg rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.ra8_lpm_init(null));
}

test "lpm_software_standby_demo: arm WUPEN0.RTCALM" {
    resetWorld();
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_arm_wupen0_bits(@intCast(c.k_ra8_lpm_wupen0_rtcalm)));
    const wupen0 = c.ra8_lpm_icu_reg32(c.k_ra8_lpm_wupen0_off).*;
    const rtcalm: u32 = @intCast(c.k_ra8_lpm_wupen0_rtcalm);
    try std.testing.expectEqual(rtcalm, wupen0 & rtcalm);
}

test "lpm_software_standby_demo: enter Software Standby ok" {
    resetWorld();
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_init(&cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_arm_wupen0_bits(@intCast(c.k_ra8_lpm_wupen0_rtcalm)));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_enter_sleep(c.k_ra8_sleep_mode_software_std));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
    try std.testing.expectEqual(@as(u8, 0), c.ra8_lpm_sysc_reg8(c.k_ra8_lpm_lpscr_off).*);
}
