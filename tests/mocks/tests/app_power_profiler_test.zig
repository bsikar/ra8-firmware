// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: fw_power_profile init + cycle through 4 modes.
//! Mirrors examples/ek_ra8d2/hil_needs_revalidation/power_profiler/src/main.c.

const std = @import("std");
const c = @import("mocks_part2_compat");

const k_profiler_tick_us: u8 = 100;
const k_profiler_standby_ms: u8 = 50;

var s_now_us: u64 = 0;

fn resetWorld() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    s_now_us = 0;
}

fn assertPrc1Locked() !void {
    const prcr = c.ra8_lpm_sysc_reg16(c.k_ra8_lpm_prcr_off).*;
    try std.testing.expect((prcr & @as(u16, @intCast(c.k_ra8_lpm_prcr_prc1_msk))) == 0);
}

fn testPpNowUs(ctx: ?*anyopaque) callconv(.c) u64 {
    _ = ctx;
    s_now_us += k_profiler_tick_us;
    return s_now_us;
}

fn makeLpmCfg() c.ra8_lpm_config_t {
    var cfg = std.mem.zeroes(c.ra8_lpm_config_t);
    cfg.io_port_keep = false;
    cfg.opa_bus_keep = true;
    cfg.sscr_fast_return = true;
    cfg.dcdc_softstart = c.k_ra8_lpm_dcssmode_128us;
    cfg.sscr_low_power = c.k_ra8_lpm_ss2lp_default;
    return cfg;
}

fn makePpCfg() c.fw_power_profile_config_t {
    var cfg = std.mem.zeroes(c.fw_power_profile_config_t);
    cfg.pulse = null;
    cfg.now_us = testPpNowUs;
    cfg.user_ctx_gpio = null;
    cfg.user_ctx_time = null;
    return cfg;
}

test "power_profiler: lpm + profiler init ok" {
    resetWorld();
    const lpm_cfg = makeLpmCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_init(&lpm_cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
    const pp_cfg = makePpCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_power_profile_init(&pp_cfg));
}

test "power_profiler: NULL pp cfg rejected" {
    resetWorld();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, c.fw_power_profile_init(null));
}

test "power_profiler: cycle 4 modes accumulates time" {
    resetWorld();
    const lpm_cfg = makeLpmCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_init(&lpm_cfg));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
    const pp_cfg = makePpCfg();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_power_profile_init(&pp_cfg));

    try std.testing.expectEqual(c.k_ra8_ok, c.fw_power_profile_mark_enter(c.k_ra8_power_profile_region_active));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_power_profile_mark_exit(c.k_ra8_power_profile_region_active));
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_power_profile_mark_enter(c.k_ra8_power_profile_region_sleep));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_enter_sleep(c.k_ra8_sleep_mode_sleep));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_power_profile_mark_exit(c.k_ra8_power_profile_region_sleep));

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_mstp_init());
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_isr_init());
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_lpm_ulpt_wake_prepare(null, null, @intCast(c.k_ra8_lpm_ulpt_default_isr_prio)),
    );
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_power_profile_mark_enter(c.k_ra8_power_profile_region_software_standby),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_ulpt_standby_ms(k_profiler_standby_ms));
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.fw_power_profile_mark_exit(c.k_ra8_power_profile_region_software_standby),
    );
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_lpm_ulpt_wake_disarm());

    var stats = std.mem.zeroes(c.fw_power_profile_stats_t);
    try std.testing.expectEqual(c.k_ra8_ok, c.fw_power_profile_get_stats(&stats));
    const active_idx: usize = @intCast(c.k_ra8_power_profile_region_active);
    const standby_idx: usize = @intCast(c.k_ra8_power_profile_region_software_standby);
    try std.testing.expect(stats.regions[active_idx].entries == 1);
    try std.testing.expect(stats.regions[active_idx].exits == 1);
    try std.testing.expect(stats.regions[active_idx].total_time_us > 0);
    try std.testing.expect(stats.regions[standby_idx].entries == 1);
    try std.testing.expect(stats.regions[standby_idx].exits == 1);
    try std.testing.expect(stats.regions[standby_idx].total_time_us > 0);
}
