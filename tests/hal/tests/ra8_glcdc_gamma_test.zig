//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the GLCDC gamma correction API.

const std = @import("std");
const c = @import("hal_part1_compat");

const k_test_ch_r: u8 = 0;
const k_test_ch_g: u8 = 1;
const k_test_ch_b: u8 = 2;
const k_test_ch_bad: u8 = 3;

const k_test_count_valid: u8 = 16;
const k_test_count_zero: u8 = 0;
const k_test_count_short: u8 = 15;
const k_test_count_over: u8 = 17;

const k_test_lut_packed: u32 = 0x020001FF;
const k_test_area_packed: u32 = 0x00400080;
const k_test_gamsw_on: u32 = 0x00000001;
const k_test_gamsw_off: u32 = 0x00000000;
const k_test_lut_reg_count: u32 = 8;
const k_test_area_reg_count: u32 = 8;

const k_gains = [_]u16{
    0x200, 0x1FF, 0x200, 0x1FF, 0x200, 0x1FF, 0x200, 0x1FF,
    0x200, 0x1FF, 0x200, 0x1FF, 0x200, 0x1FF, 0x200, 0x1FF,
};

const k_thresholds = [_]u16{
    0x040, 0x080, 0x040, 0x080, 0x040, 0x080, 0x040, 0x080,
    0x040, 0x080, 0x040, 0x080, 0x040, 0x080, 0x040, 0x080,
};

fn prep() void {
    c.ra8_fake_mmap_reset();
}

test "glcdc set_gamma R: LUT and AREA registers written" {
    prep();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_glcdc_set_gamma(c.k_ra8_glcdc_ch_r, &k_gains, &k_thresholds, k_test_count_valid),
    );

    const gam = c.ra8_glcdc_gam_regs(k_test_ch_r);
    try std.testing.expect(@intFromPtr(gam) != 0);

    for (0..k_test_lut_reg_count) |i| {
        try std.testing.expectEqual(k_test_lut_packed, gam.*.LUT[i]);
    }
    for (0..k_test_area_reg_count) |i| {
        try std.testing.expectEqual(k_test_area_packed, gam.*.AREA[i]);
    }
}

test "glcdc set_gamma G: LUT and AREA registers written" {
    prep();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_glcdc_set_gamma(c.k_ra8_glcdc_ch_g, &k_gains, &k_thresholds, k_test_count_valid),
    );

    const gam = c.ra8_glcdc_gam_regs(k_test_ch_g);
    try std.testing.expect(@intFromPtr(gam) != 0);

    for (0..k_test_lut_reg_count) |i| {
        try std.testing.expectEqual(k_test_lut_packed, gam.*.LUT[i]);
    }
    for (0..k_test_area_reg_count) |i| {
        try std.testing.expectEqual(k_test_area_packed, gam.*.AREA[i]);
    }
}

test "glcdc set_gamma B: LUT and AREA registers written" {
    prep();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_glcdc_set_gamma(c.k_ra8_glcdc_ch_b, &k_gains, &k_thresholds, k_test_count_valid),
    );

    const gam = c.ra8_glcdc_gam_regs(k_test_ch_b);
    try std.testing.expect(@intFromPtr(gam) != 0);

    for (0..k_test_lut_reg_count) |i| {
        try std.testing.expectEqual(k_test_lut_packed, gam.*.LUT[i]);
    }
    for (0..k_test_area_reg_count) |i| {
        try std.testing.expectEqual(k_test_area_packed, gam.*.AREA[i]);
    }
}

test "glcdc set_gamma: R/G/B channels are independent" {
    prep();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_glcdc_set_gamma(c.k_ra8_glcdc_ch_r, &k_gains, &k_thresholds, k_test_count_valid),
    );

    const g_gam = c.ra8_glcdc_gam_regs(k_test_ch_g);
    const b_gam = c.ra8_glcdc_gam_regs(k_test_ch_b);
    try std.testing.expect(@intFromPtr(g_gam) != 0);
    try std.testing.expect(@intFromPtr(b_gam) != 0);
    try std.testing.expectEqual(@as(u32, 0), g_gam.*.LUT[0]);
    try std.testing.expectEqual(@as(u32, 0), b_gam.*.LUT[0]);
}

test "glcdc gamma_enable true: GAMSW.GAMON=1" {
    prep();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_gamma_enable(true));

    const gamsw = c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_out_gamsw);
    try std.testing.expect(@intFromPtr(gamsw) != 0);
    try std.testing.expectEqual(k_test_gamsw_on, gamsw.*);
}

test "glcdc gamma_enable false: GAMSW.GAMON=0" {
    prep();

    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_gamma_enable(true));
    try std.testing.expectEqual(c.k_ra8_ok, c.ra8_glcdc_gamma_enable(false));

    const gamsw = c.ra8_glcdc_reg32(c.k_ra8_glcdc_off_out_gamsw);
    try std.testing.expectEqual(k_test_gamsw_off, gamsw.*);
}

test "glcdc set_gamma: null gain -> k_ra8_err_null_ptr" {
    prep();

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_glcdc_set_gamma(c.k_ra8_glcdc_ch_r, null, &k_thresholds, k_test_count_valid),
    );
}

test "glcdc set_gamma: null threshold -> k_ra8_err_null_ptr" {
    prep();

    try std.testing.expectEqual(
        c.k_ra8_err_null_ptr,
        c.ra8_glcdc_set_gamma(c.k_ra8_glcdc_ch_r, &k_gains, null, k_test_count_valid),
    );
}

test "glcdc set_gamma: channel >= count -> k_ra8_err_invalid_arg" {
    prep();

    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_glcdc_set_gamma(k_test_ch_bad, &k_gains, &k_thresholds, k_test_count_valid),
    );
}

test "glcdc set_gamma MC/DC: count != lut_depth guard" {
    prep();

    try std.testing.expectEqual(
        c.k_ra8_ok,
        c.ra8_glcdc_set_gamma(c.k_ra8_glcdc_ch_r, &k_gains, &k_thresholds, k_test_count_valid),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_glcdc_set_gamma(c.k_ra8_glcdc_ch_r, &k_gains, &k_thresholds, k_test_count_zero),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_glcdc_set_gamma(c.k_ra8_glcdc_ch_r, &k_gains, &k_thresholds, k_test_count_short),
    );
    try std.testing.expectEqual(
        c.k_ra8_err_invalid_arg,
        c.ra8_glcdc_set_gamma(c.k_ra8_glcdc_ch_r, &k_gains, &k_thresholds, k_test_count_over),
    );
}
