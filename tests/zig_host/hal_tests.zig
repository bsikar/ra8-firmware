// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig `hal` test suites ported from C (`RA8FW-1568`, part 1).

const std = @import("std");
const repo = @import("repo.zig");
const workspace = @import("../zig_build_graph/workspace/all.zig");
const mocks_support = @import("mocks_support.zig");
const special = @import("special_tests.zig");

pub const SuiteSpec = struct {
    name: []const u8,
    root_source: []const u8,
    headers: []const u8 = "",
    wrap_symbols: []const []const u8 = &.{},
};

const specs = [_]SuiteSpec{
    .{
        .name = "test_ra8_adc",
        .root_source = "hal/tests/ra8_adc_test.zig",
    },
    .{
        .name = "test_ra8_adc_scan",
        .root_source = "hal/tests/ra8_adc_scan_test.zig",
    },
    .{
        .name = "test_ra8_adc_selfdiag",
        .root_source = "hal/tests/ra8_adc_selfdiag_test.zig",
    },
    .{
        .name = "test_ra8_canfd",
        .root_source = "hal/tests/ra8_canfd_test.zig",
    },
    .{
        .name = "test_ra8_canfd_afl",
        .root_source = "hal/tests/ra8_canfd_afl_test.zig",
    },
    .{
        .name = "test_ra8_canfd_ctrl",
        .root_source = "hal/tests/ra8_canfd_ctrl_test.zig",
    },
    .{
        .name = "test_ra8_canfd_frame_cov",
        .root_source = "hal/tests/ra8_canfd_frame_cov_test.zig",
    },
    .{
        .name = "test_ra8_canfd_tdc",
        .root_source = "hal/tests/ra8_canfd_tdc_test.zig",
    },
    .{
        .name = "test_ra8_cgc",
        .root_source = "hal/tests/ra8_cgc_test.zig",
    },
    .{
        .name = "test_ra8_cgc_eswclk_cov",
        .root_source = "hal/tests/ra8_cgc_eswclk_cov_test.zig",
    },
    .{
        .name = "test_ra8_cgc_extended",
        .root_source = "hal/tests/ra8_cgc_extended_test.zig",
    },
    .{
        .name = "test_ra8_dac_b",
        .root_source = "hal/tests/ra8_dac_b_test.zig",
    },
    .{
        .name = "test_ra8_dma",
        .root_source = "hal/tests/ra8_dma_test.zig",
    },
    .{
        .name = "test_ra8_dma_cov",
        .root_source = "hal/tests/ra8_dma_cov_test.zig",
    },
    .{
        .name = "test_ra8_dmac",
        .root_source = "hal/tests/ra8_dmac_test.zig",
    },
    .{
        .name = "test_ra8_ether_phy",
        .root_source = "hal/tests/ra8_ether_phy_test.zig",
    },
    .{
        .name = "test_ra8_ether_phy_cov",
        .root_source = "hal/tests/ra8_ether_phy_cov_test.zig",
    },
    .{
        .name = "test_ra8_fuelgauge",
        .root_source = "hal/tests/ra8_fuelgauge_test.zig",
    },
    .{
        .name = "test_ra8_glcdc",
        .root_source = "hal/tests/ra8_glcdc_test.zig",
    },
    .{
        .name = "test_ra8_glcdc_gamma",
        .root_source = "hal/tests/ra8_glcdc_gamma_test.zig",
    },
    .{
        .name = "test_ra8_gpio",
        .root_source = "hal/tests/ra8_gpio_test.zig",
    },
    .{
        .name = "test_ra8_gpt",
        .root_source = "hal/tests/ra8_gpt_test.zig",
    },
    .{
        .name = "test_ra8_gpt_capture",
        .root_source = "hal/tests/ra8_gpt_capture_test.zig",
    },
    .{
        .name = "test_ra8_gpt_pwm_dma",
        .root_source = "hal/tests/ra8_gpt_pwm_dma_test.zig",
    },
    .{
        .name = "test_ra8_hw_err",
        .root_source = "hal/tests/ra8_hw_err_test.zig",
    },
    .{
        .name = "test_ra8_hw_err_cov",
        .root_source = "hal/tests/ra8_hw_err_cov_test.zig",
    },
    .{
        .name = "test_ra8_i2c",
        .root_source = "hal/tests/ra8_i2c_test.zig",
    },
    .{
        .name = "test_ra8_i3c",
        .root_source = "hal/tests/ra8_i3c_test.zig",
    },
    .{
        .name = "test_ra8_i3c_cov",
        .root_source = "hal/tests/ra8_i3c_cov_test.zig",
    },
    .{
        .name = "test_ra8_i3c_i2c",
        .root_source = "hal/tests/ra8_i3c_i2c_test.zig",
    },
};

pub fn wireSpecList(
    b: *std.Build,
    ctx: special.SpecialContext,
    list: []const SuiteSpec,
    prefix: []const u8,
) usize {
    var wanted_any = false;
    for (list) |spec| {
        if (special.matchesAnySuite(ctx, spec.name, &.{"hal"})) {
            wanted_any = true;
            break;
        }
    }
    if (!wanted_any) return 0;

    _ = prefix;
    const ra8_regs_mod = workspace.dependency(b, "ra8_hal", .{}).module("ra8_regs");
    const hal_mocks_mod = mocks_support.createHalMocksApiModuleWithFwCore(b, ctx.target, ctx.c_optimize, ctx.bundle.zig_archives.fw_core_mod);
    const hal_p1_api_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/hal_part1_api.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });
    hal_p1_api_mod.addImport("hal_mocks_api", hal_mocks_mod);
    hal_p1_api_mod.addImport("ra8_regs", ra8_regs_mod);

    const hal_p2_api_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/hal_part2_api.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });
    hal_p2_api_mod.addImport("hal_mocks_api", hal_mocks_mod);
    hal_p2_api_mod.addImport("hal_part1_api", hal_p1_api_mod);
    hal_p2_api_mod.addImport("ra8_regs", ra8_regs_mod);

    const hal_ext_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/ra8_hal_ext.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });

    var count: usize = 0;

    for (list) |spec| {
        if (!special.matchesAnySuite(ctx, spec.name, &.{"hal"})) continue;

        const test_mod = b.createModule(.{
            .root_source_file = repo.path(b, spec.root_source),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        test_mod.addImport("hal_part1_api", hal_p1_api_mod);
        test_mod.addImport("hal_part2_api", hal_p2_api_mod);
        test_mod.addImport("ra8_regs", ra8_regs_mod);
        test_mod.addImport("ra8_hal_ext", hal_ext_mod);

        const exe = b.addTest(.{
            .name = spec.name,
            .root_module = test_mod,
            .use_llvm = true,
            .use_lld = true,
        });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, "hal", spec.name);
        count += 1;
    }
    return count;
}

pub fn wireHalSuites(b: *std.Build, ctx: special.SpecialContext) usize {
    return wireSpecList(b, ctx, &specs, "hal1");
}
