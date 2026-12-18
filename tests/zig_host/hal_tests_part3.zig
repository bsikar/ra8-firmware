// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig `hal` test suites ported from C (`RA8FW-1568`, part 3).

const std = @import("std");
const hal_tests = @import("hal_tests.zig");
const special = @import("special_tests.zig");

const SuiteSpec = hal_tests.SuiteSpec;

const specs = [_]SuiteSpec{
    .{
        .name = "test_ra8_reset",
        .root_source = "hal/tests/ra8_reset_test.zig",
    },
    .{
        .name = "test_ra8_rtc",
        .root_source = "hal/tests/ra8_rtc_test.zig",
    },
    .{
        .name = "test_ra8_sau",
        .root_source = "hal/tests/ra8_sau_test.zig",
    },
    .{
        .name = "test_ra8_sbrk_trap_cov",
        .root_source = "hal/tests/ra8_sbrk_trap_cov_test.zig",
    },
    .{
        .name = "test_ra8_scb",
        .root_source = "hal/tests/ra8_scb_test.zig",
    },
    .{
        .name = "test_ra8_sci",
        .root_source = "hal/tests/ra8_sci_test.zig",
    },
    .{
        .name = "test_ra8_sci_dma_async",
        .root_source = "hal/tests/ra8_sci_dma_async_test.zig",
    },
    .{
        .name = "test_ra8_sci_lin",
        .root_source = "hal/tests/ra8_sci_lin_test.zig",
    },
    .{
        .name = "test_ra8_sci_race",
        .root_source = "hal/tests/ra8_sci_race_test.zig",
    },
    .{
        .name = "test_ra8_sci_spi",
        .root_source = "hal/tests/ra8_sci_spi_test.zig",
    },
    .{
        .name = "test_ra8_sdhi",
        .root_source = "hal/tests/ra8_sdhi_test.zig",
    },
    .{
        .name = "test_ra8_sdhi_width",
        .root_source = "hal/tests/ra8_sdhi_width_test.zig",
    },
    .{
        .name = "test_ra8_spi",
        .root_source = "hal/tests/ra8_spi_test.zig",
    },
    .{
        .name = "test_ra8_spi_b",
        .root_source = "hal/tests/ra8_spi_b_test.zig",
    },
    .{
        .name = "test_ra8_spi_b_target",
        .root_source = "hal/tests/ra8_spi_b_target_test.zig",
    },
    .{
        .name = "test_ra8_spi_b_target_cov",
        .root_source = "hal/tests/ra8_spi_b_target_cov_test.zig",
    },
    .{
        .name = "test_ra8_systick",
        .root_source = "hal/tests/ra8_systick_test.zig",
    },
    .{
        .name = "test_ra8_time",
        .root_source = "hal/tests/ra8_time_test.zig",
    },
    .{
        .name = "test_ra8_timer",
        .root_source = "hal/tests/ra8_timer_test.zig",
    },
    .{
        .name = "test_ra8_tz_partition",
        .root_source = "hal/tests/ra8_tz_partition_test.zig",
    },
    .{
        .name = "test_ra8_tz_psar",
        .root_source = "hal/tests/ra8_tz_psar_test.zig",
    },
    .{
        .name = "test_ra8_usb_hcdc",
        .root_source = "hal/tests/ra8_usb_hcdc_test.zig",
    },
    .{
        .name = "test_ra8_usb_hcdc_ecm",
        .root_source = "hal/tests/ra8_usb_hcdc_ecm_test.zig",
    },
    .{
        .name = "test_ra8_wdt",
        .root_source = "hal/tests/ra8_wdt_test.zig",
    },
    .{
        .name = "test_ra8_wdt_extended",
        .root_source = "hal/tests/ra8_wdt_extended_test.zig",
    },
    .{
        .name = "test_ra8_wdt_ofs",
        .root_source = "hal/tests/ra8_wdt_ofs_test.zig",
    },
    .{
        .name = "test_ra8_wdt_regs_cov",
        .root_source = "hal/tests/ra8_wdt_regs_cov_test.zig",
    },
    .{
        .name = "test_ra8_xspi",
        .root_source = "hal/tests/ra8_xspi_test.zig",
    },
    .{
        .name = "test_ra8_xspi_cov",
        .root_source = "hal/tests/ra8_xspi_cov_test.zig",
    },
    .{
        .name = "test_ra8_xspi_ctrl",
        .root_source = "hal/tests/ra8_xspi_ctrl_test.zig",
    },
    .{
        .name = "test_ra8_xspi_program",
        .root_source = "hal/tests/ra8_xspi_program_test.zig",
    },
};

pub fn wireHalSuites(b: *std.Build, ctx: special.SpecialContext) usize {
    return hal_tests.wireSpecList(b, ctx, &specs, "hal3");
}
