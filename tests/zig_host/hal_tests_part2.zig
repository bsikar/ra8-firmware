// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig `hal` test suites ported from C (`RA8FW-1568`, part 2).

const std = @import("std");
const hal_tests = @import("hal_tests.zig");
const special = @import("special_tests.zig");

const SuiteSpec = hal_tests.SuiteSpec;

const specs = [_]SuiteSpec{
    .{
        .name = "test_ra8_i3c_i2c_edge_cases",
        .root_source = "hal/tests/ra8_i3c_i2c_edge_cases_test.zig",
    },
    .{
        .name = "test_ra8_i3c_i2c_events",
        .root_source = "hal/tests/ra8_i3c_i2c_events_test.zig",
    },
    .{
        .name = "test_ra8_i3c_i2c_peripheral",
        .root_source = "hal/tests/ra8_i3c_i2c_peripheral_test.zig",
    },
    .{
        .name = "test_ra8_i3c_i2c_peripheral_cov",
        .root_source = "hal/tests/ra8_i3c_i2c_peripheral_cov_test.zig",
    },
    .{
        .name = "test_ra8_icu",
        .root_source = "hal/tests/ra8_icu_test.zig",
    },
    .{
        .name = "test_ra8_ipc",
        .root_source = "hal/tests/ra8_ipc_test.zig",
    },
    .{
        .name = "test_ra8_ipc_irq",
        .root_source = "hal/tests/ra8_ipc_irq_test.zig",
    },
    .{
        .name = "test_ra8_ipc_ring",
        .root_source = "hal/tests/ra8_ipc_ring_test.zig",
    },
    .{
        .name = "test_ra8_ipc_sem",
        .root_source = "hal/tests/ra8_ipc_sem_test.zig",
    },
    .{
        .name = "test_ra8_isr",
        .root_source = "hal/tests/ra8_isr_test.zig",
    },
    .{
        .name = "test_ra8_iwdt",
        .root_source = "hal/tests/ra8_iwdt_test.zig",
    },
    .{
        .name = "test_ra8_lpm",
        .root_source = "hal/tests/ra8_lpm_test.zig",
    },
    .{
        .name = "test_ra8_mipi_csi_events",
        .root_source = "hal/tests/ra8_mipi_csi_events_test.zig",
    },
    .{
        .name = "test_ra8_mipi_csi_init",
        .root_source = "hal/tests/ra8_mipi_csi_init_test.zig",
    },
    .{
        .name = "test_ra8_mipi_dsi_cmd",
        .root_source = "hal/tests/ra8_mipi_dsi_cmd_test.zig",
    },
    .{
        .name = "test_ra8_mipi_dsi_dispatch_cov",
        .root_source = "hal/tests/ra8_mipi_dsi_dispatch_cov_test.zig",
    },
    .{
        .name = "test_ra8_mipi_dsi_mcdc",
        .root_source = "hal/tests/ra8_mipi_dsi_mcdc_test.zig",
    },
    .{
        .name = "test_ra8_mipi_dsi_video",
        .root_source = "hal/tests/ra8_mipi_dsi_video_test.zig",
    },
    .{
        .name = "test_ra8_mipi_phy_init",
        .root_source = "hal/tests/ra8_mipi_phy_init_test.zig",
    },
    .{
        .name = "test_ra8_mipi_phy_lanes",
        .root_source = "hal/tests/ra8_mipi_phy_lanes_test.zig",
    },
    .{
        .name = "test_ra8_mipi_phy_ops",
        .root_source = "hal/tests/ra8_mipi_phy_ops_test.zig",
    },
    .{
        .name = "test_ra8_mstp",
        .root_source = "hal/tests/ra8_mstp_test.zig",
    },
    .{
        .name = "test_ra8_pcntr",
        .root_source = "hal/tests/ra8_pcntr_test.zig",
    },
    .{
        .name = "test_ra8_pdg",
        .root_source = "hal/tests/ra8_pdg_test.zig",
    },
    .{
        .name = "test_ra8_pdg_ctrl",
        .root_source = "hal/tests/ra8_pdg_ctrl_test.zig",
    },
    .{
        .name = "test_ra8_pdm",
        .root_source = "hal/tests/ra8_pdm_test.zig",
    },
    .{
        .name = "test_ra8_poeg",
        .root_source = "hal/tests/ra8_poeg_test.zig",
    },
    .{
        .name = "test_ra8_pwr",
        .root_source = "hal/tests/ra8_pwr_test.zig",
    },
    .{
        .name = "test_ra8_register_guard",
        .root_source = "hal/tests/ra8_register_guard_test.zig",
    },
    .{
        .name = "test_ra8_register_protection",
        .root_source = "hal/tests/ra8_register_protection_test.zig",
    },
    .{
        .name = "test_ra8_regs_guards_cov",
        .root_source = "hal/tests/ra8_regs_guards_cov_test.zig",
    },
    .{
        .name = "test_ra8_regs_umbrella",
        .root_source = "hal/tests/ra8_regs_umbrella_test.zig",
    },
};

pub fn wireHalSuites(b: *std.Build, ctx: special.SpecialContext) usize {
    return hal_tests.wireSpecList(b, ctx, &specs, "hal2");
}
