// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Integration test: WUPEN0 / WUPEN1 arm + disarm walk.
//! Mirrors examples/ek_ra8d2/lpm_wake_matrix_demo/src/main.

const std = @import("std");
const fw_core = @import("fw_core");
const err = fw_core.err;
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");
const soc = @import("ra8_regs");
const defs = @import("mock_test_defs.zig");

const lpm_poison_cause: u64 = 0xDEADBEEF_CAFEBABE;
const wake_matrix_test_wupen1_shift: u8 = 32;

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

test "lpm_wake_matrix_demo: init ok" {
    _ = wake_matrix_test_wupen1_shift;
    resetWorld();
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_init(&cfg));
}

test "lpm_wake_matrix_demo: walk WUPEN0" {
    resetWorld();
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_init(&cfg));
    try std.testing.expectEqual(err.ok, hal.direct.ra8_lpm_arm_wupen0_bits(@intCast(soc.lpm.ra8_lpm_wupen0_iwdt)));
    try std.testing.expectEqual(err.ok, hal.direct.ra8_lpm_arm_wupen0_bits(@intCast(soc.lpm.ra8_lpm_wupen0_pvd1)));
    try std.testing.expectEqual(err.ok, hal.direct.ra8_lpm_arm_wupen0_bits(@intCast(soc.lpm.ra8_lpm_wupen0_pvd2)));
    try std.testing.expectEqual(err.ok, hal.direct.ra8_lpm_arm_wupen0_bits(@intCast(soc.lpm.ra8_lpm_wupen0_vbatt)));
    try std.testing.expectEqual(err.ok, hal.direct.ra8_lpm_arm_wupen0_bits(@intCast(soc.lpm.ra8_lpm_wupen0_rtcalm)));
    try std.testing.expectEqual(err.ok, hal.direct.ra8_lpm_arm_wupen0_bits(@intCast(soc.lpm.ra8_lpm_wupen0_rtcprd)));
    const expected: u32 = @as(u32, @intCast(soc.lpm.ra8_lpm_wupen0_iwdt)) |
        @as(u32, @intCast(soc.lpm.ra8_lpm_wupen0_pvd1)) |
        @as(u32, @intCast(soc.lpm.ra8_lpm_wupen0_pvd2)) |
        @as(u32, @intCast(soc.lpm.ra8_lpm_wupen0_vbatt)) |
        @as(u32, @intCast(soc.lpm.ra8_lpm_wupen0_rtcalm)) |
        @as(u32, @intCast(soc.lpm.ra8_lpm_wupen0_rtcprd));
    try std.testing.expectEqual(expected, soc.lpm.ra8_lpm_icu_reg32(soc.lpm.ra8_lpm_wupen0_off).*);
}

test "lpm_wake_matrix_demo: walk WUPEN1" {
    resetWorld();
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_init(&cfg));
    try std.testing.expectEqual(err.ok, hal.direct.ra8_lpm_arm_wupen1_bits(@intCast(soc.lpm.ra8_lpm_wupen1_comphs0)));
    try std.testing.expectEqual(err.ok, hal.direct.ra8_lpm_arm_wupen1_bits(@intCast(soc.lpm.ra8_lpm_wupen1_sosc)));
    try std.testing.expectEqual(err.ok, hal.direct.ra8_lpm_arm_wupen1_bits(@intCast(soc.lpm.ra8_lpm_wupen1_ulpt0u)));
    try std.testing.expectEqual(err.ok, hal.direct.ra8_lpm_arm_wupen1_bits(@intCast(soc.lpm.ra8_lpm_wupen1_ulpt0a)));
    try std.testing.expectEqual(err.ok, hal.direct.ra8_lpm_arm_wupen1_bits(@intCast(soc.lpm.ra8_lpm_wupen1_ulpt0b)));
    try std.testing.expectEqual(err.ok, hal.direct.ra8_lpm_arm_wupen1_bits(@intCast(soc.lpm.ra8_lpm_wupen1_i3c0)));
    const expected: u32 = @as(u32, @intCast(soc.lpm.ra8_lpm_wupen1_comphs0)) |
        @as(u32, @intCast(soc.lpm.ra8_lpm_wupen1_sosc)) |
        @as(u32, @intCast(soc.lpm.ra8_lpm_wupen1_ulpt0u)) |
        @as(u32, @intCast(soc.lpm.ra8_lpm_wupen1_ulpt0a)) |
        @as(u32, @intCast(soc.lpm.ra8_lpm_wupen1_ulpt0b)) |
        @as(u32, @intCast(soc.lpm.ra8_lpm_wupen1_i3c0));
    try std.testing.expectEqual(expected, soc.lpm.ra8_lpm_icu_reg32(soc.lpm.ra8_lpm_wupen1_off).*);
}

test "lpm_wake_matrix_demo: disarm all" {
    resetWorld();
    const cfg = makeDemoCfg();
    try std.testing.expectEqual(err.ok, hal.abi.ra8_lpm_init(&cfg));
    try std.testing.expectEqual(err.ok, hal.direct.ra8_lpm_arm_wupen0_bits(0xFFFF_FFFF));
    try std.testing.expectEqual(err.ok, hal.direct.ra8_lpm_arm_wupen1_bits(0xFFFF_FFFF));
    try std.testing.expectEqual(err.ok, hal.direct.ra8_lpm_clear_wupen0_bits(0xFFFF_FFFF));
    try std.testing.expectEqual(err.ok, hal.direct.ra8_lpm_clear_wupen1_bits(0xFFFF_FFFF));
    try std.testing.expectEqual(@as(u32, 0), soc.lpm.ra8_lpm_icu_reg32(soc.lpm.ra8_lpm_wupen0_off).*);
    try std.testing.expectEqual(@as(u32, 0), soc.lpm.ra8_lpm_icu_reg32(soc.lpm.ra8_lpm_wupen1_off).*);
    var cause: u64 = lpm_poison_cause;
    try std.testing.expectEqual(err.ok, hal.direct.ra8_lpm_get_exit_cause(&cause));
    try std.testing.expectEqual(@as(u64, 0), cause);
}
