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
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_i3c_i2c.h"
        \\#include "ra8_i3c_i2c_regs.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_i3c_i2c_events",
        .root_source = "hal/tests/ra8_i3c_i2c_events_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_i3c_i2c.h"
        \\#include "ra8_i3c_i2c_internal.h"
        \\#include "ra8_i3c_i2c_regs.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_i3c_i2c_peripheral",
        .root_source = "hal/tests/ra8_i3c_i2c_peripheral_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_i3c_i2c_peripheral.h"
        \\#include "ra8_i3c_i2c_regs.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_mstp_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_i3c_i2c_peripheral_cov",
        .root_source = "hal/tests/ra8_i3c_i2c_peripheral_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_i3c_i2c_peripheral.h"
        \\#include "ra8_i3c_i2c_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_icu",
        .root_source = "hal/tests/ra8_icu_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_icu.h"
        \\#include "ra8_icu_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_ipc",
        .root_source = "hal/tests/ra8_ipc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_ipc.h"
        \\#include "ra8_ipc_regs.h"
        \\#include "ra8_isr.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_ipc_irq",
        .root_source = "hal/tests/ra8_ipc_irq_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_ipc.h"
        \\#include "ra8_ipc_regs.h"
        \\#include "ra8_isr.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_ipc_ring",
        .root_source = "hal/tests/ra8_ipc_ring_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_ipc.h"
        \\#include "ra8_ipc_regs.h"
        \\#include "ra8_isr.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_ipc_sem",
        .root_source = "hal/tests/ra8_ipc_sem_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_ipc.h"
        \\#include "ra8_ipc_regs.h"
        \\#include "ra8_isr.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_isr",
        .root_source = "hal/tests/ra8_isr_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_elc_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_icu_regs.h"
        \\#include "ra8_isr.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_iwdt",
        .root_source = "hal/tests/ra8_iwdt_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_iwdt.h"
        \\#include "ra8_iwdt_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_lpm",
        .root_source = "hal/tests/ra8_lpm_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_elc_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_isr.h"
        \\#include "ra8_lpm.h"
        \\#include "ra8_lpm_regs.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_ulpt_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_mipi_csi_events",
        .root_source = "hal/tests/ra8_mipi_csi_events_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mipi_csi.h"
        \\#include "ra8_mipi_csi_regs.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_mipi_csi_init",
        .root_source = "hal/tests/ra8_mipi_csi_init_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mipi_csi.h"
        \\#include "ra8_mipi_csi_regs.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_mipi_dsi_cmd",
        .root_source = "hal/tests/ra8_mipi_dsi_cmd_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mipi_dsi.h"
        \\#include "ra8_mipi_dsi_regs.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_mipi_dsi_dispatch_cov",
        .root_source = "hal/tests/ra8_mipi_dsi_dispatch_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mipi_dsi.h"
        \\#include "ra8_mipi_dsi_regs.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_mipi_dsi_mcdc",
        .root_source = "hal/tests/ra8_mipi_dsi_mcdc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mipi_dsi.h"
        \\#include "ra8_mipi_dsi_regs.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_mipi_dsi_video",
        .root_source = "hal/tests/ra8_mipi_dsi_video_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mipi_dsi.h"
        \\#include "ra8_mipi_dsi_regs.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_mipi_phy_init",
        .root_source = "hal/tests/ra8_mipi_phy_init_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mipi_phy.h"
        \\#include "ra8_mipi_phy_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_mipi_phy_lanes",
        .root_source = "hal/tests/ra8_mipi_phy_lanes_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mipi_phy.h"
        \\#include "ra8_mipi_phy_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_mipi_phy_ops",
        .root_source = "hal/tests/ra8_mipi_phy_ops_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mipi_phy.h"
        \\#include "ra8_mipi_phy_regs.h"
        \\#include "ra8_mstp_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_mstp",
        .root_source = "hal/tests/ra8_mstp_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_mstp_internal.h"
        \\#include "ra8_mstp_regs.h"
        \\#include "ra8_target_model.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_pcntr",
        .root_source = "hal/tests/ra8_pcntr_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_pcntr.h"
        \\#include "ra8_port_constants.h"
        \\#include "ra8_port_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_pdg",
        .root_source = "hal/tests/ra8_pdg_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_gpt_regs.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_pdg.h"
        \\#include "ra8_pdg_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_pdg_ctrl",
        .root_source = "hal/tests/ra8_pdg_ctrl_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_gpt_regs.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_pdg.h"
        \\#include "ra8_pdg_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_pdm",
        .root_source = "hal/tests/ra8_pdm_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_audio.h"
        \\#include "ra8_audio_source_pdm.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_irq.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_fake_time.h"
        \\#include "ra8_isr.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_mstp_regs.h"
        \\#include "ra8_pdm.h"
        \\#include "ra8_pdm_regs.h"
        \\#include "ra8_pin_validator.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_poeg",
        .root_source = "hal/tests/ra8_poeg_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_poeg.h"
        \\#include "ra8_poeg_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_pwr",
        .root_source = "hal/tests/ra8_pwr_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_cgc.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_lpm_regs.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_mstp_regs.h"
        \\#include "ra8_pwr.h"
        \\#include "ra8_system_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_register_guard",
        .root_source = "hal/tests/ra8_register_guard_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_register_guard.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_register_protection",
        .root_source = "hal/tests/ra8_register_protection_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_register_protection.h"
        \\#include "ra8_system_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_regs_guards_cov",
        .root_source = "hal/tests/ra8_regs_guards_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_acmphs_regs.h"
        \\#include "ra8_cnecc_regs.h"
        \\#include "ra8_dotf_regs.h"
        \\#include "ra8_port_regs.h"
        \\#include "ra8_ssie_regs.h"
        \\#include "ra8_ulpt_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_regs_umbrella",
        .root_source = "hal/tests/ra8_regs_umbrella_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_regs.h"
        \\
        ,
    },
};

pub fn wireHalSuites(b: *std.Build, ctx: special.SpecialContext) usize {
    return hal_tests.wireSpecList(b, ctx, &specs, "hal2");
}
