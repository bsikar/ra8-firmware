//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! White-box line-coverage tests for the PLL2 + USB clock driver (ra8_cgc_usb.c).

const std = @import("std");
const c = @import("hal_part1_compat");

var s_clear_result: c.ra8_err_t = c.k_ra8_ok;
var s_set_fail_bit: i32 = -1;

const k_cov_hococr_hcstp: u8 = @as(u8, 1) << @intCast(c.k_ra8_hococr_hcstp);
const k_cov_pll2_mul: u8 = 80;

fn covReset() void {
    c.ra8_fake_mmap_reset();
    s_clear_result = c.k_ra8_ok;
    s_set_fail_bit = -1;
}

export fn internal_mock_wait_oscsf_clear(bit: u8) callconv(.c) c.ra8_err_t {
    _ = bit;
    return s_clear_result;
}

export fn internal_mock_wait_oscsf_set(bit: u8) callconv(.c) c.ra8_err_t {
    if (@as(i32, bit) == s_set_fail_bit) {
        return c.k_ra8_err_hw_timeout;
    }
    return c.k_ra8_ok;
}

test "pll2: full program + lock succeeds when polls pass" {
    covReset();
    s_clear_result = c.k_ra8_ok;
    s_set_fail_bit = -1;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_cgc_pll2_enable_cov(k_cov_pll2_mul, 0, c.k_ra8_plodiv_div4));
}

test "pll2: stop-wait poll timeout propagates" {
    covReset();
    s_clear_result = c.k_ra8_err_hw_timeout;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_cgc_pll2_enable_cov(k_cov_pll2_mul, 0, c.k_ra8_plodiv_div4));
}

test "ensure_hoco: clears HCSTP, returns the stabilization poll result" {
    covReset();
    c.ra8_sys_hococr().* = k_cov_hococr_hcstp;
    s_set_fail_bit = -1;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_cgc_ensure_hoco_running_for_usb_ck_cov());

    covReset();
    c.ra8_sys_hococr().* = k_cov_hococr_hcstp;
    s_set_fail_bit = @intCast(c.k_ra8_oscsf_bit_hocosf);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_cgc_ensure_hoco_running_for_usb_ck_cov());
}

test "usbfs: HOCO stabilization poll timeout aborts before handshake" {
    covReset();
    s_set_fail_bit = @intCast(c.k_ra8_oscsf_bit_hocosf);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_cgc_usbfs_clock_enable_cov());
}

test "usbfs: USBCKCR SREQ/SRDY handshake times out" {
    covReset();
    c.ra8_sys_hococr().* = k_cov_hococr_hcstp;
    s_set_fail_bit = -1;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_cgc_usbfs_clock_enable_cov());
}

test "usbhs: main-XTAL stabilization poll timeout aborts" {
    covReset();
    s_set_fail_bit = @intCast(c.k_ra8_oscsf_bit_moscsf);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_cgc_usbhs_pll_enable_cov());
}

test "usbhs: PLL2 enable failure propagates" {
    covReset();
    s_set_fail_bit = @intCast(c.k_ra8_oscsf_bit_pll2sf);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_cgc_usbhs_pll_enable_cov());
}

test "usbhs: HOCO stabilization poll timeout aborts before handshake" {
    covReset();
    s_set_fail_bit = @intCast(c.k_ra8_oscsf_bit_hocosf);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_cgc_usbhs_pll_enable_cov());
}

test "usbhs: USB60CKCR SREQ/SRDY handshake times out" {
    covReset();
    s_set_fail_bit = -1;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_cgc_usbhs_pll_enable_cov());
}
