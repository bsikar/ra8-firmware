//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Coverage-raising tests for ra8_cgc_eswclk.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const hal = @import("ra8_hal");

const cgc_divider_settings: u16 = 255;
const eswclk_wait_first: u32 = 0;
const eswclk_wait_second: u32 = 1;

const ra8_eswckdivcr_div2_code: u8 = 1;
const ra8_eswckdivcr_div4_code: u8 = 2;

fn eswclkTestReset() void {
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
}

test "eswclk hz null pointer rejected" {
    eswclkTestReset();
    try std.testing.expectEqual(fw_core.err.null_ptr, hal.abi.ra8_cgc_eswclk_hz(null));
}

test "eswclk hz before init returns 0" {
    eswclkTestReset();
    var hz: u32 = 1;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_cgc_eswclk_hz(&hz));
    try std.testing.expectEqual(@as(u32, 0), hz);
}

test "eswclk init happy path and hz query" {
    eswclkTestReset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_cgc_eswclk_init());

    var hz: u32 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_cgc_eswclk_hz(&hz));
    try std.testing.expectEqual(@as(u32, 250000000), hz);
}

test "eswclk init programs ESWCKCR/ESWPCKCR to PLL1P" {
    eswclkTestReset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_cgc_eswclk_init());

    const sel_mask: u8 = @intCast(soc.system.ra8_eswckcr_mask_sel);
    const sreq_mask: u8 = @as(u8, 1) << @intCast(soc.system.ra8_eswckcr_bit_sreq);

    try std.testing.expectEqual(@as(u8, soc.system.ra8_eswcksel_pll1p), soc.system.ra8_sys_eswckcr().* & sel_mask);
    try std.testing.expectEqual(@as(u8, 0), soc.system.ra8_sys_eswckcr().* & sreq_mask);
    try std.testing.expectEqual(ra8_eswckdivcr_div4_code, soc.system.ra8_sys_eswckdivcr().*);

    try std.testing.expectEqual(@as(u8, soc.system.ra8_eswcksel_pll1p), soc.system.ra8_sys_eswpckcr().* & sel_mask);
    try std.testing.expectEqual(@as(u8, 0), soc.system.ra8_sys_eswpckcr().* & sreq_mask);
    try std.testing.expectEqual(ra8_eswckdivcr_div2_code, soc.system.ra8_sys_eswpckdivcr().*);
}

test "eswclk init fails when ethphyclk mstp refcount saturated" {
    eswclkTestReset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());

    for (0..cgc_divider_settings) |_| {
        try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_enable(soc.mstp.ra8_mstp_ethphyclk));
    }

    var ref: u8 = 0;
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_get_refcount(soc.mstp.ra8_mstp_ethphyclk, &ref));
    try std.testing.expectEqual(@as(u8, 255), ref);

    try std.testing.expectEqual(fw_core.err.invalid_state, hal.abi.ra8_cgc_eswclk_init());
    _ = hal.abi.ra8_mstp_init();
}

test "eswclk init HOCO stabilisation timeout" {
    eswclkTestReset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());

    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_wait(soc.system.ra8_sys_oscsf()));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.abi.ra8_cgc_eswclk_init());
}

test "eswclk init PDCSF/PDPGSF stuck legs" {
    eswclkTestReset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(soc.system.ra8_sys_pdctreswm(), eswclk_wait_first));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.abi.ra8_cgc_eswclk_init());

    eswclkTestReset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(soc.system.ra8_sys_pdctreswm(), eswclk_wait_second));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.abi.ra8_cgc_eswclk_init());
}

test "eswclk init ESWCKCR/ESWPCKCR handshake timeout legs" {
    eswclkTestReset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(soc.system.ra8_sys_eswckcr(), eswclk_wait_first));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.abi.ra8_cgc_eswclk_init());

    eswclkTestReset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(soc.system.ra8_sys_eswckcr(), eswclk_wait_second));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.abi.ra8_cgc_eswclk_init());

    eswclkTestReset();
    try std.testing.expectEqual(fw_core.err.ok, hal.abi.ra8_mstp_init());
    try std.testing.expectEqual(fw_core.err.ok, mocks.ra8_fake_mmio_fail_nth_wait(soc.system.ra8_sys_eswpckcr(), eswclk_wait_first));
    try std.testing.expectEqual(fw_core.err.hw_timeout, hal.abi.ra8_cgc_eswclk_init());
}
