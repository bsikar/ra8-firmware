//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Complementary white-box line-coverage tests for the PLL2 + USB clock driver (ra8_cgc_usb.c).

const std = @import("std");
const c = @import("hal_part1_compat");

const SrdyMode = enum(u8) {
    follow = 0,
    stuck_high = 1,
};

const k_cov2_pll2_mul: u8 = 80;
const k_cov2_pll2_ok_quarters: u8 = 0;
const k_cov2_pll2_bad_quarters: u8 = 4;
const k_cov2_pll2_zero_mul: u8 = 0;
const k_cov2_hococr_hcstp: u8 = @as(u8, 1) << @intCast(c.k_ra8_hococr_hcstp);

var s_clear_result: c.ra8_err_t = c.k_ra8_ok;
var s_set_fail_bit: i32 = -1;
var s_srdy_mode: SrdyMode = .follow;
var s_usbfs_ckcr: u8 = 0;
var s_usb60ckcr: u8 = 0;

fn cov2ApplySrdy(reg: *volatile u8) void {
    const sreq: u8 = @as(u8, 1) << @intCast(c.k_ra8_usbckcr_bit_sreq);
    const srdy: u8 = @as(u8, 1) << @intCast(c.k_ra8_usbckcr_bit_srdy);
    if (s_srdy_mode == .stuck_high or (reg.* & sreq) != 0) {
        reg.* = reg.* | srdy;
    } else {
        reg.* = reg.* & ~srdy;
    }
}

export fn internal_mock_ra8_sys_usbckcr() callconv(.c) [*c]volatile u8 {
    cov2ApplySrdy(&s_usbfs_ckcr);
    return &s_usbfs_ckcr;
}

export fn internal_mock_ra8_sys_usb60ckcr() callconv(.c) [*c]volatile u8 {
    cov2ApplySrdy(&s_usb60ckcr);
    return &s_usb60ckcr;
}

fn covReset() void {
    c.ra8_fake_mmap_reset();
    s_clear_result = c.k_ra8_ok;
    s_set_fail_bit = -1;
    s_srdy_mode = .follow;
    s_usbfs_ckcr = 0;
    s_usb60ckcr = 0;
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

test "pll2: zero-mul + bad-quarters reject; already-locked skips; ok programs" {
    covReset();

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_cgc_pll2_enable_cov2(k_cov2_pll2_zero_mul, k_cov2_pll2_ok_quarters, c.k_ra8_plodiv_div4),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_cgc_pll2_enable_cov2(k_cov2_pll2_mul, k_cov2_pll2_bad_quarters, c.k_ra8_plodiv_div4),
    );

    covReset();
    c.ra8_sys_oscsf().* = @as(u8, 1) << @intCast(c.k_ra8_oscsf_bit_pll2sf);
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_cgc_pll2_enable_cov2(k_cov2_pll2_mul, k_cov2_pll2_ok_quarters, c.k_ra8_plodiv_div4),
    );

    covReset();
    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_cgc_pll2_enable_cov2(k_cov2_pll2_mul, k_cov2_pll2_ok_quarters, c.k_ra8_plodiv_div4),
    );
}

test "usbfs: inner PLL2 lock timeout aborts before the handshake" {
    covReset();
    s_set_fail_bit = @intCast(c.k_ra8_oscsf_bit_pll2sf);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_cgc_usbfs_clock_enable_cov2());
}

test "usbfs: HOCO stabilization poll timeout aborts before handshake" {
    covReset();
    s_set_fail_bit = @intCast(c.k_ra8_oscsf_bit_hocosf);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_cgc_usbfs_clock_enable_cov2());
}

test "usbfs: HCSTP restart + USBCKCR second-wait (SRDY=0) timeout" {
    covReset();
    c.ra8_sys_hococr().* = k_cov2_hococr_hcstp;
    s_set_fail_bit = -1;
    s_srdy_mode = .stuck_high;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_cgc_usbfs_clock_enable_cov2());
}

test "usbfs: full bring-up succeeds when SRDY acknowledges" {
    covReset();
    s_set_fail_bit = -1;
    s_srdy_mode = .follow;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_cgc_usbfs_clock_enable_cov2());
}

test "ensure_hoco: clears HCSTP then returns the stabilization poll result" {
    covReset();
    c.ra8_sys_hococr().* = k_cov2_hococr_hcstp;
    s_set_fail_bit = -1;
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_cgc_ensure_hoco_running_for_usb_ck_cov2());
}

test "usbhs: PLL2 enable failure propagates after MOSCSF is stable" {
    covReset();
    s_set_fail_bit = @intCast(c.k_ra8_oscsf_bit_pll2sf);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_cgc_usbhs_pll_enable_cov2());
}

test "usbhs: HOCO stabilization poll timeout aborts before handshake" {
    covReset();
    s_set_fail_bit = @intCast(c.k_ra8_oscsf_bit_hocosf);
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_cgc_usbhs_pll_enable_cov2());
}

test "usbhs: HCSTP restart + USB60CKCR second-wait (SRDY=0) timeout" {
    covReset();
    c.ra8_sys_hococr().* = k_cov2_hococr_hcstp;
    s_set_fail_bit = -1;
    s_srdy_mode = .stuck_high;
    try std.testing.expectEqual(c.k_ra8_err_hw_timeout, c.ra8_cgc_usbhs_pll_enable_cov2());
}
