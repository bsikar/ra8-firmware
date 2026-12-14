//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `soc_ra8`: canonical pure-Zig register definitions and
//! inline MMIO helpers for all RA8 SoC peripherals. Zero C or libc dependencies.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const soc_mod = b.addModule("soc_ra8", .{
        .root_source_file = b.path("src/root.zig"),
    });

    // Freestanding Cortex-M85 verification: ensures zero @cImport / libc deps.
    const arm_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
        .os_tag = .freestanding,
        .abi = .eabihf,
    });
    const arm_mod = b.createModule(.{
        .root_source_file = b.path("tests/freestanding_check.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    arm_mod.addImport("soc_ra8", soc_mod);
    const arm_lib = b.addLibrary(.{
        .name = "soc_ra8_freestanding_check",
        .linkage = .static,
        .root_module = arm_mod,
    });
    arm_lib.bundle_compiler_rt = false;
    const freestanding_step = b.step(
        "freestanding-check",
        "Verify pure-Zig thumb-freestanding-eabihf Cortex-M85 compilation",
    );
    freestanding_step.dependOn(&arm_lib.step);

    // Host tests (unit tests + optional C-header parity check via lazy translate_c).
    const test_step = b.step("test", "Run pure-Zig soc_ra8 unit and parity tests");

    const unit_mod = b.createModule(.{
        .root_source_file = b.path("tests/soc_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    unit_mod.addImport("soc_ra8", soc_mod);
    const unit_tests = b.addTest(.{ .root_module = unit_mod });
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);

    if (b.pkg_hash.len == 0) {
        if (b.lazyImport(@This(), "translate_c")) |translate_c| {
            if (b.lazyDependency("translate_c", .{})) |translate_c_dep| {
                const wf = b.addWriteFiles();
                const umbrella_h = wf.add("soc_ra8_parity_umbrella.h",
                    \\#include "ra8_port_constants.h"
                    \\#include "ra8_acmphs_regs.h"
                    \\#include "ra8_adc_b_regs.h"
                    \\#include "ra8_agt_regs.h"
                    \\#include "ra8_bkup_regs.h"
                    \\#include "ra8_bscan_regs.h"
                    \\#include "ra8_cac_regs.h"
                    \\#include "ra8_canfd_regs.h"
                    \\#include "ra8_ceu_regs.h"
                    \\#include "ra8_cgc_regs.h"
                    \\#include "ra8_cnecc_regs.h"
                    \\#include "ra8_crc_regs.h"
                    \\#include "ra8_dac_b_regs.h"
                    \\#include "ra8_dlm_regs.h"
                    \\#include "ra8_dmac_regs.h"
                    \\#include "ra8_doc_regs.h"
                    \\#include "ra8_dotf_regs.h"
                    \\#include "ra8_drw_regs.h"
                    \\#include "ra8_dtc_regs.h"
                    \\#include "ra8_elc_regs.h"
                    \\#include "ra8_etha_regs.h"
                    \\#include "ra8_ether_regs.h"
                    \\#include "ra8_flash_regs.h"
                    \\#include "ra8_fuelgauge_max17048_regs.h"
                    \\#include "ra8_glcdc_regs.h"
                    \\#include "ra8_gpt_regs.h"
                    \\#include "ra8_i2c_regs.h"
                    \\#include "ra8_i3c_regs.h"
                    \\#include "ra8_i3c_i2c_regs.h"
                    \\#include "ra8_icu_regs.h"
                    \\#include "ra8_ipc_regs.h"
                    \\#include "ra8_iwdt_regs.h"
                    \\#include "ra8_lpm_regs.h"
                    \\#include "ra8_lvd_regs.h"
                    \\#include "ra8_mipi_csi_regs.h"
                    \\#include "ra8_mipi_dsi_regs.h"
                    \\#include "ra8_mipi_phy_regs.h"
                    \\#include "ra8_mpu_regs.h"
                    \\#include "ra8_mrms_regs.h"
                    \\#include "ra8_mstp_regs.h"
                    \\#include "ra8_npu_regs.h"
                    \\#include "ra8_ospi_regs.h"
                    \\#include "ra8_pdg_regs.h"
                    \\#include "ra8_pdm_regs.h"
                    \\#include "ra8_pfs_regs.h"
                    \\#include "ra8_poeg_regs.h"
                    \\#include "ra8_port_regs.h"
                    \\#include "ra8_reset_regs.h"
                    \\#include "ra8_rmac_regs.h"
                    \\#include "ra8_rsip_regs.h"
                    \\#include "ra8_rtc_regs.h"
                    \\#include "ra8_sau_regs.h"
                    \\#include "ra8_sci_regs.h"
                    \\#include "ra8_sdhi_regs.h"
                    \\#include "ra8_sdramc_regs.h"
                    \\#include "ra8_spi_regs.h"
                    \\#include "ra8_sram_regs.h"
                    \\#include "ra8_ssie_regs.h"
                    \\#include "ra8_system_regs.h"
                    \\#include "ra8_touch_gt911_regs.h"
                    \\#include "ra8_tsn_regs.h"
                    \\#include "ra8_ulpt_regs.h"
                    \\#include "ra8_usb_regs.h"
                    \\#include "ra8_vin_regs.h"
                    \\#include "ra8_vreg_regs.h"
                    \\#include "ra8_wdt_regs.h"
                );
                const translator: translate_c.Translator = .init(translate_c_dep, .{
                    .c_source_file = umbrella_h,
                    .target = target,
                    .optimize = optimize,
                    .link_libc = false,
                });
                translator.defineCMacro("RA8_OFF_TARGET", "1");
                translator.defineCMacro("RA8_HAS_NPU", "1");
                translator.defineCMacro("static_assert", "_Static_assert");
                translator.defineCMacro("alignas", "_Alignas");
                translator.defineCMacro("alignof", "_Alignof");
                translator.defineCMacro("nullptr", "((void*)0)");
                translator.addIncludePath(b.path("inc"));
                translator.addIncludePath(b.path("../../libs/ra8_core/inc"));
                translator.addIncludePath(b.path("../../libs/ra8_hal/inc"));

                const parity_mod = b.createModule(.{
                    .root_source_file = b.path("tests/parity_test.zig"),
                    .target = target,
                    .optimize = optimize,
                });
                parity_mod.addImport("soc_ra8", soc_mod);
                parity_mod.addImport("c", translator.mod);
                const parity_tests = b.addTest(.{ .root_module = parity_mod });
                test_step.dependOn(&b.addRunArtifact(parity_tests).step);
            }
        }
    }
}
