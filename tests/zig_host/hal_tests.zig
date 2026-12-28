// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig `hal` test suites ported from C (`RA8FW-1568`, part 1).

const std = @import("std");
const repo = @import("repo.zig");
const workspace = @import("../../build/workspace/all.zig");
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
        .root_source = "hal/tests/ra8_adc.zig",
    },
    .{
        .name = "test_ra8_adc_scan",
        .root_source = "hal/tests/ra8_adc_scan.zig",
    },
    .{
        .name = "test_ra8_adc_selfdiag",
        .root_source = "hal/tests/ra8_adc_selfdiag.zig",
    },
    .{
        .name = "test_ra8_canfd",
        .root_source = "hal/tests/ra8_canfd.zig",
    },
    .{
        .name = "test_ra8_canfd_afl",
        .root_source = "hal/tests/ra8_canfd_afl.zig",
    },
    .{
        .name = "test_ra8_canfd_ctrl",
        .root_source = "hal/tests/ra8_canfd_ctrl.zig",
    },
    .{
        .name = "test_ra8_canfd_frame_cov",
        .root_source = "hal/tests/ra8_canfd_frame_cov.zig",
    },
    .{
        .name = "test_ra8_canfd_tdc",
        .root_source = "hal/tests/ra8_canfd_tdc.zig",
    },
    .{
        .name = "test_ra8_cgc",
        .root_source = "hal/tests/ra8_cgc.zig",
    },
    .{
        .name = "test_ra8_cgc_eswclk_cov",
        .root_source = "hal/tests/ra8_cgc_eswclk_cov.zig",
    },
    .{
        .name = "test_ra8_cgc_extended",
        .root_source = "hal/tests/ra8_cgc_extended.zig",
    },
    .{
        .name = "test_ra8_dac_b",
        .root_source = "hal/tests/ra8_dac_b.zig",
    },
    .{
        .name = "test_ra8_dma",
        .root_source = "hal/tests/ra8_dma.zig",
    },
    .{
        .name = "test_ra8_dma_cov",
        .root_source = "hal/tests/ra8_dma_cov.zig",
    },
    .{
        .name = "test_ra8_dmac",
        .root_source = "hal/tests/ra8_dmac.zig",
    },
    .{
        .name = "test_ra8_ether_phy",
        .root_source = "hal/tests/ra8_ether_phy.zig",
    },
    .{
        .name = "test_ra8_ether_phy_cov",
        .root_source = "hal/tests/ra8_ether_phy_cov.zig",
    },
    .{
        .name = "test_ra8_fuelgauge",
        .root_source = "hal/tests/ra8_fuelgauge.zig",
    },
    .{
        .name = "test_ra8_glcdc",
        .root_source = "hal/tests/ra8_glcdc.zig",
    },
    .{
        .name = "test_ra8_glcdc_gamma",
        .root_source = "hal/tests/ra8_glcdc_gamma.zig",
    },
    .{
        .name = "test_ra8_gpio",
        .root_source = "hal/tests/ra8_gpio.zig",
    },
    .{
        .name = "test_ra8_gpt",
        .root_source = "hal/tests/ra8_gpt.zig",
    },
    .{
        .name = "test_ra8_gpt_capture",
        .root_source = "hal/tests/ra8_gpt_capture.zig",
    },
    .{
        .name = "test_ra8_gpt_pwm_dma",
        .root_source = "hal/tests/ra8_gpt_pwm_dma.zig",
    },
    .{
        .name = "test_ra8_hw_err",
        .root_source = "hal/tests/ra8_hw_err.zig",
    },
    .{
        .name = "test_ra8_hw_err_cov",
        .root_source = "hal/tests/ra8_hw_err_cov.zig",
    },
    .{
        .name = "test_ra8_i2c",
        .root_source = "hal/tests/ra8_i2c.zig",
    },
    .{
        .name = "test_ra8_i3c",
        .root_source = "hal/tests/ra8_i3c.zig",
    },
    .{
        .name = "test_ra8_i3c_cov",
        .root_source = "hal/tests/ra8_i3c_cov.zig",
    },
    .{
        .name = "test_ra8_i3c_i2c",
        .root_source = "hal/tests/ra8_i3c_i2c.zig",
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
    const ra8_regs_mod = ctx.bundle.zig_archives.ra8_regs_mod;
    const hal_mocks_mod = mocks_support.createHalMocksApiModuleWithFwCore(b, ctx.target, ctx.c_optimize, ctx.bundle.zig_archives.fw_core_mod, ra8_regs_mod);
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
    hal_p2_api_mod.addImport("ra8_tz_secure_boot", workspace.dependency(b, "ra8_tz_secure_boot", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("ra8_tz_secure_boot"));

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
