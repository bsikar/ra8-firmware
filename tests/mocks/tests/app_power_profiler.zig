// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: fw_power_profile init + cycle through 4 modes.
//! Host mock tests mirroring `examples/ek_ra8d2/power_profiler`..

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const fw_power_profile = @import("fw_power_profile");
const defs = @import("mock_test_defs.zig");

const profiler_tick_us: u8 = 100;
const profiler_standby_ms: u8 = 50;

var now_us: u64 = 0;

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    now_us = 0;
}

fn assertPrc1Locked() !void {
    const prcr = soc.lpm.ra8_lpm_sysc_reg16(soc.lpm.ra8_lpm_prcr_off).*;
    try std.testing.expect((prcr & @as(u16, @intCast(soc.lpm.ra8_lpm_prcr_prc1_msk))) == 0);
}

fn testPpNowUs(ctx: ?*anyopaque) u64 {
    _ = ctx;
    now_us += profiler_tick_us;
    return now_us;
}

fn makeLpmCfg() defs.Ra8LpmConfig {
    var cfg: defs.Ra8LpmConfig = .{};
    cfg.io_port_keep = false;
    cfg.opa_bus_keep = true;
    cfg.sscr_fast_return = true;
    cfg.dcdc_softstart = soc.lpm.ra8_lpm_dcssmode_128us;
    cfg.sscr_low_power = soc.lpm.ra8_lpm_ss2lp_default;
    return cfg;
}

fn makePpCfg() fw_power_profile.Config {
    var cfg: fw_power_profile.Config = .{};
    cfg.pulse = null;
    cfg.now_us = testPpNowUs;
    cfg.user_ctx_gpio = null;
    cfg.user_ctx_time = null;
    return cfg;
}

test "power_profiler: lpm + profiler init ok" {
    resetWorld();
    const lpm_cfg = makeLpmCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_init(&lpm_cfg));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
    const pp_cfg = makePpCfg();
    try std.testing.expectEqual(err.ok, fw_power_profile.init(&pp_cfg));
}

test "power_profiler: NULL pp cfg rejected" {
    resetWorld();
    try std.testing.expectEqual(err.null_ptr, fw_power_profile.init(null));
}

test "power_profiler: cycle 4 modes accumulates time" {
    resetWorld();
    const lpm_cfg = makeLpmCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_init(&lpm_cfg));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
    const pp_cfg = makePpCfg();
    try std.testing.expectEqual(err.ok, fw_power_profile.init(&pp_cfg));

    try std.testing.expectEqual(err.ok, fw_power_profile.markEnter(defs.ra8_power_profile_region_active));
    try std.testing.expectEqual(err.ok, fw_power_profile.markExit(defs.ra8_power_profile_region_active));
    try std.testing.expectEqual(err.ok, fw_power_profile.markEnter(defs.ra8_power_profile_region_sleep));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_enter_sleep(soc.lpm.ra8_sleep_mode_sleep));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
    try std.testing.expectEqual(err.ok, fw_power_profile.markExit(defs.ra8_power_profile_region_sleep));

    try std.testing.expectEqual(err.ok, hal.abi.ra8_mstp_init());
    try std.testing.expectEqual(err.ok, hal.abi.ra8_isr_init());
    try std.testing.expectEqual(
        err.ok,
        hal.abi.ra8_lpm_ulpt_wake_prepare(null, null, @intCast(defs.ra8_lpm_ulpt_default_isr_prio)),
    );
    try std.testing.expectEqual(
        err.ok,
        fw_power_profile.markEnter(defs.ra8_power_profile_region_software_standby),
    );
    try std.testing.expectEqual(err.ok, hal.direct.ra8_lpm_ulpt_standby_ms(profiler_standby_ms));
    try std.testing.expectEqual(
        err.ok,
        fw_power_profile.markExit(defs.ra8_power_profile_region_software_standby),
    );
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_ulpt_wake_disarm());

    var stats: fw_power_profile.Stats = .{};
    try std.testing.expectEqual(err.ok, fw_power_profile.getStats(&stats));
    const active_idx: usize = @intCast(defs.ra8_power_profile_region_active);
    const standby_idx: usize = @intCast(defs.ra8_power_profile_region_software_standby);
    try std.testing.expect(stats.regions[active_idx].entries == 1);
    try std.testing.expect(stats.regions[active_idx].exits == 1);
    try std.testing.expect(stats.regions[active_idx].total_time_us > 0);
    try std.testing.expect(stats.regions[standby_idx].entries == 1);
    try std.testing.expect(stats.regions[standby_idx].exits == 1);
    try std.testing.expect(stats.regions[standby_idx].total_time_us > 0);
}
