//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for ra8_cgc (Clock Generation Circuit).

const std = @import("std");
const hal = @import("ra8_hal");
const c = @import("hal_part1_api");

const cgc_ctx_token: i32 = 0xCAFE;
const ra8_cgc_test_all_oscsf: u8 = 0xFF;
const ra8_cgc_test_mrcfreq_fast: u32 = 200;
const ra8_cgc_test_satisfy_iter: u32 = 2;

var ostd_count: i32 = 0;
var ostd_last_val: i32 = 0;

fn cgcTestReset() void {
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
}

fn stubOstdHandler(ctx: ?*anyopaque) callconv(.c) void {
    ostd_count += 1;
    if (ctx) |ptr| {
        const val_ptr: *const i32 = @ptrCast(@alignCast(ptr));
        ostd_last_val = val_ptr.*;
    }
}

test "cgc get_clock_hz null out" {
    cgcTestReset();
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_cgc_get_clock_hz(c.k_ra8_clock_id_cpuclk0, null));
}

test "cgc get_clock_hz all ids" {
    cgcTestReset();

    const ids = [_]c.Ra8ClockId{
        c.k_ra8_clock_id_cpuclk0,
        c.k_ra8_clock_id_cpuclk1,
        c.k_ra8_clock_id_iclk,
        c.k_ra8_clock_id_pclka,
        c.k_ra8_clock_id_pclkb,
        c.k_ra8_clock_id_pclkc,
        c.k_ra8_clock_id_pclkd,
        c.k_ra8_clock_id_pclke,
        c.k_ra8_clock_id_fclk,
        c.k_ra8_clock_id_mriclk,
    };
    for (ids) |id| {
        var hz: u32 = 0;
        try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_cgc_get_clock_hz(id, &hz));
        try std.testing.expect(hz != 0);
    }
}

test "cgc get_clock_hz out of range" {
    cgcTestReset();
    var hz: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_cgc_get_clock_hz(@as(c.Ra8ClockId, 200), &hz));
}

test "cgc init happy (oscsf preseeded)" {
    cgcTestReset();
    c.ra8_sys_oscsf().* = ra8_cgc_test_all_oscsf;

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_cgc_init());

    var hz: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_cgc_get_clock_hz(c.k_ra8_clock_id_cpuclk0, &hz));
    try std.testing.expect(hz != 0);
}

test "cgc init programs SRAMWTSC.WTEN" {
    cgcTestReset();
    c.ra8_sys_oscsf().* = ra8_cgc_test_all_oscsf;

    const sram = c.ra8_sram_regs();
    sram.*.SRAMWTSC = 0;

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_cgc_init());
    try std.testing.expectEqual(@as(u16, c.k_ra8_sram_wtsc_wten), sram.*.SRAMWTSC);
}

test "cgc init main-osc timeout" {
    cgcTestReset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(c.ra8_sys_oscsf()));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.direct.ra8_cgc_init());
}

test "cgc init oscsf wait succeeds after N polls" {
    cgcTestReset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_satisfy_after(c.ra8_sys_oscsf(), ra8_cgc_test_satisfy_iter));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_cgc_init());
}

test "cgc init VSCMTSF timeout" {
    cgcTestReset();
    c.ra8_sys_oscsf().* = ra8_cgc_test_all_oscsf;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(c.ra8_sys_vscr()));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.direct.ra8_cgc_init());
}

test "cgc init MRCFREQ/MREFREQ latch timeout" {
    cgcTestReset();
    c.ra8_sys_oscsf().* = ra8_cgc_test_all_oscsf;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(c.ra8_mrms_mrcfreq()));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.direct.ra8_cgc_init());

    cgcTestReset();
    c.ra8_sys_oscsf().* = ra8_cgc_test_all_oscsf;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(c.ra8_mrms_mrefreq()));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.direct.ra8_cgc_init());
}

test "cgc init SCICKCR handshake timeout legs" {
    cgcTestReset();
    c.ra8_sys_oscsf().* = ra8_cgc_test_all_oscsf;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(c.ra8_sys_scickcr(), 0));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.direct.ra8_cgc_init());

    cgcTestReset();
    c.ra8_sys_oscsf().* = ra8_cgc_test_all_oscsf;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_nth_wait(c.ra8_sys_scickcr(), 1));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.direct.ra8_cgc_init());
}

test "cgc init PFB threshold arms" {
    cgcTestReset();
    c.ra8_sys_oscsf().* = ra8_cgc_test_all_oscsf;
    c.ra8_mrms_mrcfreq().* = ra8_cgc_test_mrcfreq_fast;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_cgc_init());
    try std.testing.expectEqual(@as(u32, c.k_ra8_mrcpfb_enable), c.ra8_mrms_mrcpfb().*);

    cgcTestReset();
    c.ra8_sys_oscsf().* = ra8_cgc_test_all_oscsf;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_cgc_init());
    try std.testing.expectEqual(@as(u32, c.k_ra8_mrcpfb_disable), c.ra8_mrms_mrcpfb().*);
}

test "cgc use_hoco happy (oscsf preseeded)" {
    cgcTestReset();
    c.ra8_sys_oscsf().* = ra8_cgc_test_all_oscsf;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_cgc_use_hoco());
}

test "cgc use_hoco timeout" {
    cgcTestReset();
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_fake_mmio_fail_wait(c.ra8_sys_oscsf()));
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, hal.direct.ra8_cgc_use_hoco());
}

test "cgc switch_pll1_target: updates cpuclk0 reading" {
    cgcTestReset();
    c.ra8_sys_oscsf().* = ra8_cgc_test_all_oscsf;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_cgc_init());

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_cgc_switch_pll1_target(500000000));
    var hz: u32 = 0;
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_cgc_get_clock_hz(c.k_ra8_clock_id_cpuclk0, &hz));
    try std.testing.expectEqual(@as(u32, 500000000), hz);

    try std.testing.expectEqual(c.k_ra8_err_invalid_arg, hal.direct.ra8_cgc_switch_pll1_target(0));
}

test "cgc stop detection: handler fires via fake trigger" {
    cgcTestReset();
    ostd_count = 0;
    ostd_last_val = 0;

    var ctx_val: i32 = cgc_ctx_token;
    try std.testing.expectEqual(c.k_ra8_err_null_ptr, hal.direct.ra8_cgc_enable_stop_detection(null, &ctx_val));
    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_cgc_enable_stop_detection(stubOstdHandler, &ctx_val));

    hal.direct.ra8_cgc_fake_trigger_stop_detection();
    try std.testing.expectEqual(@as(i32, 1), ostd_count);
    try std.testing.expectEqual(@as(i32, 0xCAFE), ostd_last_val);

    try std.testing.expectEqual(c.k_ra8_ok, hal.direct.ra8_cgc_disable_stop_detection());
    hal.direct.ra8_cgc_fake_trigger_stop_detection();
    try std.testing.expectEqual(@as(i32, 1), ostd_count);
}

test "cgc MC/DC: PDCTRESWM power-on decision" {
    const pdde_mask: u8 = @as(u8, 1) << 0;
    const pdcsf_mask: u8 = @as(u8, 1) << 6;
    const pdpgsf_mask: u8 = @as(u8, 1) << 7;

    cgcTestReset();
    c.ra8_sys_oscsf().* = @as(u8, 1) << 0;
    c.ra8_sys_pdctreswm().* = pdde_mask | pdpgsf_mask;
    try std.testing.expectEqual(c.k_ra8_ok, hal.abi.ra8_cgc_eswclk_init());
    try std.testing.expectEqual(@as(u8, 0), c.ra8_sys_pdctreswm().* & pdde_mask);

    cgcTestReset();
    c.ra8_sys_oscsf().* = @as(u8, 1) << 0;
    c.ra8_sys_pdctreswm().* = pdde_mask | pdcsf_mask | pdpgsf_mask;
    try std.testing.expectEqual(c.k_ra8_ok, hal.abi.ra8_cgc_eswclk_init());
    try std.testing.expectEqual(pdde_mask, c.ra8_sys_pdctreswm().* & pdde_mask);

    cgcTestReset();
    c.ra8_sys_oscsf().* = @as(u8, 1) << 0;
    c.ra8_sys_pdctreswm().* = pdde_mask;
    try std.testing.expectEqual(c.k_ra8_ok, hal.abi.ra8_cgc_eswclk_init());
    try std.testing.expectEqual(pdde_mask, c.ra8_sys_pdctreswm().* & pdde_mask);
}
