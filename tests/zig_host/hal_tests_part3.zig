// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig `hal` test suites (part 3).

const std = @import("std");
const hal_tests = @import("hal_tests.zig");
const repo = @import("repo.zig");
const special = @import("special_tests.zig");

const SuiteSpec = hal_tests.SuiteSpec;

const specs = [_]SuiteSpec{
    .{
        .name = "test_ra8_reset",
        .root_source = "hal/tests/ra8_reset.zig",
    },
    .{
        .name = "test_ra8_rtc",
        .root_source = "hal/tests/ra8_rtc.zig",
    },
    .{
        .name = "test_ra8_sau",
        .root_source = "hal/tests/ra8_sau.zig",
    },
    .{
        .name = "test_ra8_sbrk_trap_cov",
        .root_source = "hal/tests/ra8_sbrk_trap_cov.zig",
    },
    .{
        .name = "test_ra8_scb",
        .root_source = "hal/tests/ra8_scb.zig",
    },
    .{
        .name = "test_ra8_sci",
        .root_source = "hal/tests/ra8_sci.zig",
    },
    .{
        .name = "test_ra8_sci_dma_async",
        .root_source = "hal/tests/ra8_sci_dma_async.zig",
    },
    .{
        .name = "test_ra8_sci_lin",
        .root_source = "hal/tests/ra8_sci_lin.zig",
    },
    .{
        .name = "test_ra8_sci_race",
        .root_source = "hal/tests/ra8_sci_race.zig",
    },
    .{
        .name = "test_ra8_sci_spi",
        .root_source = "hal/tests/ra8_sci_spi.zig",
    },
    .{
        .name = "test_ra8_sdhi",
        .root_source = "hal/tests/ra8_sdhi.zig",
    },
    .{
        .name = "test_ra8_sdhi_width",
        .root_source = "hal/tests/ra8_sdhi_width.zig",
    },
    .{
        .name = "test_ra8_spi",
        .root_source = "hal/tests/ra8_spi.zig",
    },
    .{
        .name = "test_ra8_spi_b",
        .root_source = "hal/tests/ra8_spi_b.zig",
    },
    .{
        .name = "test_ra8_spi_b_target",
        .root_source = "hal/tests/ra8_spi_b_target.zig",
    },
    .{
        .name = "test_ra8_spi_b_target_cov",
        .root_source = "hal/tests/ra8_spi_b_target_cov.zig",
    },
    .{
        .name = "test_ra8_systick",
        .root_source = "hal/tests/ra8_systick.zig",
    },
    .{
        .name = "test_ra8_time",
        .root_source = "hal/tests/ra8_time.zig",
    },
    .{
        .name = "test_ra8_timer",
        .root_source = "hal/tests/ra8_timer.zig",
    },
    .{
        .name = "test_ra8_tz_partition",
        .root_source = "hal/tests/ra8_tz_partition.zig",
    },
    .{
        .name = "test_ra8_tz_psar",
        .root_source = "hal/tests/ra8_tz_psar.zig",
    },
    .{
        .name = "test_ra8_usb_hcdc",
        .root_source = "hal/tests/ra8_usb_hcdc.zig",
    },
    .{
        .name = "test_ra8_usb_hcdc_ecm",
        .root_source = "hal/tests/ra8_usb_hcdc_ecm.zig",
    },
    .{
        .name = "test_ra8_wdt",
        .root_source = "hal/tests/ra8_wdt.zig",
    },
    .{
        .name = "test_ra8_wdt_extended",
        .root_source = "hal/tests/ra8_wdt_extended.zig",
    },
    .{
        .name = "test_ra8_wdt_ofs",
        .root_source = "hal/tests/ra8_wdt_ofs.zig",
    },
    .{
        .name = "test_ra8_wdt_regs_cov",
        .root_source = "hal/tests/ra8_wdt_regs_cov.zig",
    },
    .{
        .name = "test_ra8_xspi",
        .root_source = "hal/tests/ra8_xspi.zig",
    },
    .{
        .name = "test_ra8_xspi_cov",
        .root_source = "hal/tests/ra8_xspi_cov.zig",
    },
    .{
        .name = "test_ra8_xspi_ctrl",
        .root_source = "hal/tests/ra8_xspi_ctrl.zig",
    },
    .{
        .name = "test_ra8_xspi_program",
        .root_source = "hal/tests/ra8_xspi_program.zig",
    },
};

fn wireStandaloneHalTest(
    b: *std.Build,
    ctx: special.SpecialContext,
    name: []const u8,
    root_source: []const u8,
    dep_name: []const u8,
    dep_mod: *std.Build.Module,
) usize {
    if (!special.matchesAnySuite(ctx, name, &.{"hal"})) return 0;
    const mod = b.createModule(.{
        .root_source_file = repo.path(b, root_source),
        .target = ctx.target,
        .optimize = ctx.host_optimize,
    });
    mod.addImport(dep_name, dep_mod);
    const exe = b.addTest(.{
        .name = name,
        .root_module = mod,
    });
    ctx.build_step.dependOn(&exe.step);
    ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
    special.recordTest(b, ctx.manifest, "hal", name);
    return 1;
}

pub fn wireHalSuites(b: *std.Build, ctx: special.SpecialContext) usize {
    var count = hal_tests.wireSpecList(b, ctx, &specs, "hal3");

    const fpu_probe_mod = b.createModule(.{
        .root_source_file = repo.path(b, "../libs/hal/ra8_hal/src/fpu_probe.zig"),
        .target = ctx.target,
        .optimize = ctx.host_optimize,
    });
    count += wireStandaloneHalTest(b, ctx, "test_ra8_fpu_probe", "hal/tests/ra8_fpu_probe.zig", "ra8_fpu_probe", fpu_probe_mod);

    const ethosu_opts = b.addOptions();
    ethosu_opts.addOption([]const u8, "pkg_id", "test_ethosu");
    ethosu_opts.addOption(bool, "has_core_arch", false);
    ethosu_opts.addOption(bool, "periph_ns_alias", false);
    const ethosu_mod = b.createModule(.{
        .root_source_file = repo.path(b, "../libs/hal/ra8_hal/src/ethosu.zig"),
        .target = ctx.target,
        .optimize = ctx.host_optimize,
        .imports = &.{.{ .name = "ra8_hal_options", .module = ethosu_opts.createModule() }},
    });
    count += wireStandaloneHalTest(b, ctx, "test_ra8_ethosu", "hal/tests/ra8_ethosu.zig", "ra8_ethosu", ethosu_mod);

    const vt_mod = b.createModule(.{
        .root_source_file = repo.path(b, "../libs/hal/ra8_hal/src/boot/vector_table.zig"),
        .target = ctx.target,
        .optimize = ctx.host_optimize,
    });
    count += wireStandaloneHalTest(b, ctx, "test_ra8_vector_table", "hal/tests/ra8_vector_table.zig", "ra8_vector_table", vt_mod);

    const cam_abi_mod = b.createModule(.{
        .root_source_file = repo.path(b, "../libs/drivers/fw_camera/src/abi_types.zig"),
        .target = ctx.target,
        .optimize = ctx.host_optimize,
    });
    const ov_opts = b.addOptions();
    ov_opts.addOption([]const u8, "pkg_id", "test_ov5640_open");
    ov_opts.addOption(bool, "has_core_arch", false);
    ov_opts.addOption(bool, "periph_ns_alias", false);
    ov_opts.addOption(bool, "has_fw_ov5640", false);
    const ov5640_open_mod = b.createModule(.{
        .root_source_file = repo.path(b, "../libs/hal/ra8_hal/src/camera_ov5640_open.zig"),
        .target = ctx.target,
        .optimize = ctx.host_optimize,
    });
    ov5640_open_mod.addImport("camera_abi_types", cam_abi_mod);
    ov5640_open_mod.addImport("ra8_hal_options", ov_opts.createModule());
    count += wireStandaloneHalTest(b, ctx, "test_ra8_camera_ov5640_open", "hal/tests/ra8_camera_ov5640_open.zig", "ra8_camera_ov5640_open", ov5640_open_mod);

    return count;
}
