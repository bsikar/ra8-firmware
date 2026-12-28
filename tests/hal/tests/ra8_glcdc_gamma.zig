//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Unit tests for the GLCDC gamma correction API.

const std = @import("std");
const fw_core = @import("fw_core");
const soc = @import("ra8_regs");
const mocks = @import("ra8_test_mocks");
const ht = @import("hal_test_types.zig");
const hal = @import("ra8_hal");

const test_ch_r: u8 = 0;
const test_ch_g: u8 = 1;
const test_ch_b: u8 = 2;
const test_ch_bad: u8 = 3;

const test_count_valid: u8 = 16;
const test_count_zero: u8 = 0;
const test_count_short: u8 = 15;
const test_count_over: u8 = 17;

const test_lut_packed: u32 = 0x020001FF;
const test_area_packed: u32 = 0x00400080;
const test_gamsw_on: u32 = 0x00000001;
const test_gamsw_off: u32 = 0x00000000;
const test_lut_reg_count: u32 = 8;
const test_area_reg_count: u32 = 8;

const gains = [_]u16{
    0x200, 0x1FF, 0x200, 0x1FF, 0x200, 0x1FF, 0x200, 0x1FF,
    0x200, 0x1FF, 0x200, 0x1FF, 0x200, 0x1FF, 0x200, 0x1FF,
};

const thresholds = [_]u16{
    0x040, 0x080, 0x040, 0x080, 0x040, 0x080, 0x040, 0x080,
    0x040, 0x080, 0x040, 0x080, 0x040, 0x080, 0x040, 0x080,
};

fn prep() void {
    mocks.ra8_fake_mmap_reset();
}

test "glcdc set_gamma R: LUT and AREA registers written" {
    prep();

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_glcdc_set_gamma(ht.ra8_glcdc_ch_r, &gains, &thresholds, test_count_valid),
    );

    const gam = soc.glcdc.ra8_glcdc_gam_regs(test_ch_r);
    try std.testing.expect(@intFromPtr(gam) != 0);

    for (0..test_lut_reg_count) |i| {
        try std.testing.expectEqual(test_lut_packed, gam.*.LUT[i]);
    }
    for (0..test_area_reg_count) |i| {
        try std.testing.expectEqual(test_area_packed, gam.*.AREA[i]);
    }
}

test "glcdc set_gamma G: LUT and AREA registers written" {
    prep();

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_glcdc_set_gamma(ht.ra8_glcdc_ch_g, &gains, &thresholds, test_count_valid),
    );

    const gam = soc.glcdc.ra8_glcdc_gam_regs(test_ch_g);
    try std.testing.expect(@intFromPtr(gam) != 0);

    for (0..test_lut_reg_count) |i| {
        try std.testing.expectEqual(test_lut_packed, gam.*.LUT[i]);
    }
    for (0..test_area_reg_count) |i| {
        try std.testing.expectEqual(test_area_packed, gam.*.AREA[i]);
    }
}

test "glcdc set_gamma B: LUT and AREA registers written" {
    prep();

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_glcdc_set_gamma(ht.ra8_glcdc_ch_b, &gains, &thresholds, test_count_valid),
    );

    const gam = soc.glcdc.ra8_glcdc_gam_regs(test_ch_b);
    try std.testing.expect(@intFromPtr(gam) != 0);

    for (0..test_lut_reg_count) |i| {
        try std.testing.expectEqual(test_lut_packed, gam.*.LUT[i]);
    }
    for (0..test_area_reg_count) |i| {
        try std.testing.expectEqual(test_area_packed, gam.*.AREA[i]);
    }
}

test "glcdc set_gamma: R/G/B channels are independent" {
    prep();

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_glcdc_set_gamma(ht.ra8_glcdc_ch_r, &gains, &thresholds, test_count_valid),
    );

    const green_gam = soc.glcdc.ra8_glcdc_gam_regs(test_ch_g);
    const blue_gam = soc.glcdc.ra8_glcdc_gam_regs(test_ch_b);
    try std.testing.expect(@intFromPtr(green_gam) != 0);
    try std.testing.expect(@intFromPtr(blue_gam) != 0);
    try std.testing.expectEqual(@as(u32, 0), green_gam.*.LUT[0]);
    try std.testing.expectEqual(@as(u32, 0), blue_gam.*.LUT[0]);
}

test "glcdc gamma_enable true: GAMSW.GAMON=1" {
    prep();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_gamma_enable(true));

    const gamsw = soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_out_gamsw);
    try std.testing.expect(@intFromPtr(gamsw) != 0);
    try std.testing.expectEqual(test_gamsw_on, gamsw.*);
}

test "glcdc gamma_enable false: GAMSW.GAMON=0" {
    prep();

    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_gamma_enable(true));
    try std.testing.expectEqual(fw_core.err.ok, hal.direct.ra8_glcdc_gamma_enable(false));

    const gamsw = soc.glcdc.ra8_glcdc_reg32(soc.glcdc.ra8_glcdc_off_out_gamsw);
    try std.testing.expectEqual(test_gamsw_off, gamsw.*);
}

test "glcdc set_gamma: null gain -> k_ra8_err_null_ptr" {
    prep();

    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_glcdc_set_gamma(ht.ra8_glcdc_ch_r, null, &thresholds, test_count_valid),
    );
}

test "glcdc set_gamma: null threshold -> k_ra8_err_null_ptr" {
    prep();

    try std.testing.expectEqual(
        fw_core.err.null_ptr,
        hal.direct.ra8_glcdc_set_gamma(ht.ra8_glcdc_ch_r, &gains, null, test_count_valid),
    );
}

test "glcdc set_gamma: channel >= count -> k_ra8_err_invalid_arg" {
    prep();

    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_glcdc_set_gamma(test_ch_bad, &gains, &thresholds, test_count_valid),
    );
}

test "glcdc set_gamma MC/DC: count != lut_depth guard" {
    prep();

    try std.testing.expectEqual(
        fw_core.err.ok,
        hal.direct.ra8_glcdc_set_gamma(ht.ra8_glcdc_ch_r, &gains, &thresholds, test_count_valid),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_glcdc_set_gamma(ht.ra8_glcdc_ch_r, &gains, &thresholds, test_count_zero),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_glcdc_set_gamma(ht.ra8_glcdc_ch_r, &gains, &thresholds, test_count_short),
    );
    try std.testing.expectEqual(
        fw_core.err.invalid_arg,
        hal.direct.ra8_glcdc_set_gamma(ht.ra8_glcdc_ch_r, &gains, &thresholds, test_count_over),
    );
}
