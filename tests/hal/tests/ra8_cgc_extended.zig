//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Extended unit tests for ra8_cgc covering previously uncovered paths.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const cgc_ext_all_oscsf: u8 = 0xFF;
const cgc_ext_second_wait: u32 = 1;

var cgc_ext_ostd_count: i32 = 0;

fn cgcExtReset() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
}

fn stubOstd(ctx: ?*anyopaque) callconv(.c) void {
    _ = ctx;
    cgc_ext_ostd_count += 1;
}

test "cgc get_clock_hz before init returns MOCO default" {
    cgcExtReset();
    var hz: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_cgc_get_clock_hz(ht.ra8_clock_id_cpuclk1, &hz));
    try std.testing.expect(hz != 0);
}

test "cgc switch_pll1_target rejects 0 hz" {
    cgcExtReset();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.direct.ra8_cgc_switch_pll1_target(0));
}

test "cgc switch_pll1_target ok updates cpuclk0" {
    cgcExtReset();
    soc.system.ra8_sys_oscsf().* = cgc_ext_all_oscsf;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_cgc_init());

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_cgc_switch_pll1_target(250000000));
    var hz: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_cgc_get_clock_hz(ht.ra8_clock_id_cpuclk0, &hz));
    try std.testing.expectEqual(@as(u32, 250000000), hz);
}

test "cgc enable_stop_detection null handler rejected" {
    cgcExtReset();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.direct.ra8_cgc_enable_stop_detection(null, null));
}

test "cgc stop detection no fire when disabled" {
    cgcExtReset();
    cgc_ext_ostd_count = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_cgc_enable_stop_detection(stubOstd, null));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_cgc_disable_stop_detection());
    hal.direct.ra8_cgc_fake_trigger_stop_detection();
    try std.testing.expectEqual(@as(i32, 0), cgc_ext_ostd_count);
}

test "cgc pll2_enable zero mul_int rejected" {
    cgcExtReset();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_cgc_pll2_enable(0, 0, soc.cgc.ra8_plodiv_div4));
}

test "cgc pll2_enable bad mul_quarters rejected" {
    cgcExtReset();
    try std.testing.expectEqual(fw_core.err.invalid_arg, hal.abi.ra8_cgc_pll2_enable(80, 4, soc.cgc.ra8_plodiv_div4));
}

test "cgc pll2_enable returns ok when PLL2 already locked" {
    cgcExtReset();
    soc.system.ra8_sys_oscsf().* = @as(u8, 1) << @intCast(soc.system.ra8_oscsf_bit_pll2sf);
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_cgc_pll2_enable(80, 0, soc.cgc.ra8_plodiv_div4));
}

test "cgc pll2_enable happy path" {
    cgcExtReset();
    soc.system.ra8_sys_oscsf().* = cgc_ext_all_oscsf;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_cgc_pll2_enable(80, 0, soc.cgc.ra8_plodiv_div4));
}

test "cgc pll2_enable times out when PLL2 never locks" {
    cgcExtReset();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(soc.system.ra8_sys_oscsf(), cgc_ext_second_wait));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.abi.ra8_cgc_pll2_enable(80, 0, soc.cgc.ra8_plodiv_div4));
}

test "cgc usbfs_clock_enable ok with OSCSF preseeded" {
    cgcExtReset();
    soc.system.ra8_sys_oscsf().* = cgc_ext_all_oscsf;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_cgc_usbfs_clock_enable());
}

test "cgc usbfs_clock_enable times out when PLL2 never locks" {
    cgcExtReset();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(soc.system.ra8_sys_oscsf(), cgc_ext_second_wait));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.abi.ra8_cgc_usbfs_clock_enable());
}

test "cgc usbhs_pll_enable ok with OSCSF preseeded" {
    cgcExtReset();
    soc.system.ra8_sys_oscsf().* = cgc_ext_all_oscsf;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_cgc_usbhs_pll_enable());
}

test "cgc usbhs_pll_enable times out when MOSCSF never sets" {
    cgcExtReset();
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(soc.system.ra8_sys_oscsf()));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.abi.ra8_cgc_usbhs_pll_enable());
}
