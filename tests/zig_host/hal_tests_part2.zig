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
        .root_source = "hal/tests/ra8_i3c_i2c_edge_cases.zig",
    },
    .{
        .name = "test_ra8_i3c_i2c_events",
        .root_source = "hal/tests/ra8_i3c_i2c_events.zig",
    },
    .{
        .name = "test_ra8_i3c_i2c_peripheral",
        .root_source = "hal/tests/ra8_i3c_i2c_peripheral.zig",
    },
    .{
        .name = "test_ra8_i3c_i2c_peripheral_cov",
        .root_source = "hal/tests/ra8_i3c_i2c_peripheral_cov.zig",
    },
    .{
        .name = "test_ra8_icu",
        .root_source = "hal/tests/ra8_icu.zig",
    },
    .{
        .name = "test_ra8_ipc",
        .root_source = "hal/tests/ra8_ipc.zig",
    },
    .{
        .name = "test_ra8_ipc_irq",
        .root_source = "hal/tests/ra8_ipc_irq.zig",
    },
    .{
        .name = "test_ra8_ipc_ring",
        .root_source = "hal/tests/ra8_ipc_ring.zig",
    },
    .{
        .name = "test_ra8_ipc_sem",
        .root_source = "hal/tests/ra8_ipc_sem.zig",
    },
    .{
        .name = "test_ra8_isr",
        .root_source = "hal/tests/ra8_isr.zig",
    },
    .{
        .name = "test_ra8_iwdt",
        .root_source = "hal/tests/ra8_iwdt.zig",
    },
    .{
        .name = "test_ra8_lpm",
        .root_source = "hal/tests/ra8_lpm.zig",
    },
    .{
        .name = "test_ra8_mipi_csi_events",
        .root_source = "hal/tests/ra8_mipi_csi_events.zig",
    },
    .{
        .name = "test_ra8_mipi_csi_init",
        .root_source = "hal/tests/ra8_mipi_csi_init.zig",
    },
    .{
        .name = "test_ra8_mipi_dsi_cmd",
        .root_source = "hal/tests/ra8_mipi_dsi_cmd.zig",
    },
    .{
        .name = "test_ra8_mipi_dsi_dispatch_cov",
        .root_source = "hal/tests/ra8_mipi_dsi_dispatch_cov.zig",
    },
    .{
        .name = "test_ra8_mipi_dsi_mcdc",
        .root_source = "hal/tests/ra8_mipi_dsi_mcdc.zig",
    },
    .{
        .name = "test_ra8_mipi_dsi_video",
        .root_source = "hal/tests/ra8_mipi_dsi_video.zig",
    },
    .{
        .name = "test_ra8_mipi_phy_init",
        .root_source = "hal/tests/ra8_mipi_phy_init.zig",
    },
    .{
        .name = "test_ra8_mipi_phy_lanes",
        .root_source = "hal/tests/ra8_mipi_phy_lanes.zig",
    },
    .{
        .name = "test_ra8_mipi_phy_ops",
        .root_source = "hal/tests/ra8_mipi_phy_ops.zig",
    },
    .{
        .name = "test_ra8_mstp",
        .root_source = "hal/tests/ra8_mstp.zig",
    },
    .{
        .name = "test_ra8_pcntr",
        .root_source = "hal/tests/ra8_pcntr.zig",
    },
    .{
        .name = "test_ra8_pdg",
        .root_source = "hal/tests/ra8_pdg.zig",
    },
    .{
        .name = "test_ra8_pdg_ctrl",
        .root_source = "hal/tests/ra8_pdg_ctrl.zig",
    },
    .{
        .name = "test_ra8_pdm",
        .root_source = "hal/tests/ra8_pdm.zig",
    },
    .{
        .name = "test_ra8_poeg",
        .root_source = "hal/tests/ra8_poeg.zig",
    },
    .{
        .name = "test_ra8_pwr",
        .root_source = "hal/tests/ra8_pwr.zig",
    },
    .{
        .name = "test_ra8_register_guard",
        .root_source = "hal/tests/ra8_register_guard.zig",
    },
    .{
        .name = "test_ra8_register_protection",
        .root_source = "hal/tests/ra8_register_protection.zig",
    },
    .{
        .name = "test_ra8_regs_guards_cov",
        .root_source = "hal/tests/ra8_regs_guards_cov.zig",
    },
    .{
        .name = "test_ra8_regs_umbrella",
        .root_source = "hal/tests/ra8_regs_umbrella.zig",
    },
};

pub fn wireHalSuites(b: *std.Build, ctx: special.SpecialContext) usize {
    return hal_tests.wireSpecList(b, ctx, &specs, "hal2");
}
