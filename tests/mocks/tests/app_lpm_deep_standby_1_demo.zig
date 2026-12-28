// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: LPM init + DPSIER2.DRTCAIE + WUPEN0.RTCALM + DSBY1.
//! Mirrors examples/ek_ra8d2/lpm_deep_standby_1_demo/src/main.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const defs = @import("mock_test_defs.zig");

fn resetWorld() void {
    mocks.ra8_fake_mmap_reset();
}

fn makeDemoCfg() defs.Ra8LpmConfig {
    var cfg: defs.Ra8LpmConfig = .{};
    cfg.io_port_keep = false;
    cfg.opa_bus_keep = true;
    cfg.sscr_fast_return = false;
    cfg.dcdc_softstart = soc.lpm.ra8_lpm_dcssmode_128us;
    cfg.sscr_low_power = soc.lpm.ra8_lpm_ss2lp_default;
    return cfg;
}

fn assertPrc1Locked() !void {
    const prcr = soc.lpm.ra8_lpm_sysc_reg16(soc.lpm.ra8_lpm_prcr_off).*;
    try std.testing.expect((prcr & @as(u16, @intCast(soc.lpm.ra8_lpm_prcr_prc1_msk))) == 0);
}

test "lpm_deep_standby_1_demo: init ok" {
    resetWorld();
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_init(&cfg));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
}

test "lpm_deep_standby_1_demo: NULL cfg rejected" {
    resetWorld();
    try std.testing.expectEqual(err.null_ptr, hal.abi.ra8_lpm_init(null));
}

test "lpm_deep_standby_1_demo: arm DPSIER2.DRTCAIE" {
    resetWorld();
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_init(&cfg));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
    try std.testing.expectEqual(
        err.ok,
        hal.direct.ra8_lpm_arm_dpsier(soc.lpm.ra8_lpm_dpsier_idx_2, @intCast(soc.lpm.ra8_lpm_dpsier2_drtcaie_mask)),
    );
    try std.testing.expectEqual(
        @as(u8, @intCast(soc.lpm.ra8_lpm_dpsier2_drtcaie_mask)),
        soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_dpsier2_off).*,
    );
}

test "lpm_deep_standby_1_demo: enter Deep Standby 1 ok" {
    resetWorld();
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_init(&cfg));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
    try std.testing.expectEqual(
        err.ok,
        hal.direct.ra8_lpm_arm_dpsier(soc.lpm.ra8_lpm_dpsier_idx_2, @intCast(soc.lpm.ra8_lpm_dpsier2_drtcaie_mask)),
    );
    try std.testing.expectEqual(err.ok, hal.direct.ra8_lpm_arm_wupen0_bits(@intCast(soc.lpm.ra8_lpm_wupen0_rtcalm)));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_prcr_unlock());
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_enter_sleep(soc.lpm.ra8_sleep_mode_deep_standby_1));
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_prcr_relock());
    try assertPrc1Locked();
    try std.testing.expectEqual(@as(u8, 0), soc.lpm.ra8_lpm_sysc_reg8(soc.lpm.ra8_lpm_lpscr_off).*);
}
