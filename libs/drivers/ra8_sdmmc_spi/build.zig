//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_sdmmc_spi`: the SPI-mode SD card driver core and
//! exported driver entry points.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");
    const build_options = b.addOptions();
    build_options.addOption([]const u8, "pkg", "ra8_sdmmc_spi");
    build_options.addOption(bool, "use_archive_state", false);
    const build_config_mod = build_options.createModule();
    _ = b.addModule("ra8_sdmmc_spi", .{
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "ra8_hal", .module = hal_mod },
            .{ .name = "build_config", .module = build_config_mod },
        },
        .root_source_file = b.path("src/ra8_sdmmc_spi.zig"),
        .target = target,
        .optimize = optimize,
    });

    const test_core_mod = b.createModule(.{
        .root_source_file = b.path("tests/test_fw_core.zig"),
        .target = target,
        .optimize = optimize,
    });
    const test_hal_mod = b.createModule(.{
        .root_source_file = b.path("tests/test_ra8_hal.zig"),
        .target = target,
        .optimize = optimize,
    });
    const test_imports = &[_]std.Build.Module.Import{
        .{ .name = "fw_core", .module = test_core_mod },
        .{ .name = "ra8_hal", .module = test_hal_mod },
        .{ .name = "build_config", .module = build_config_mod },
    };

    const internal_mod = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const internal_tests = b.addTest(.{ .root_module = internal_mod });

    const sdmmc_mod = b.createModule(.{
        .imports = test_imports,
        .root_source_file = b.path("src/sdmmc_spi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const sdmmc_tests = b.addTest(.{ .root_module = sdmmc_mod });

    const test_step = b.step("test", "Run Zig ra8_sdmmc_spi tests");
    test_step.dependOn(&b.addRunArtifact(internal_tests).step);
    test_step.dependOn(&b.addRunArtifact(sdmmc_tests).step);
}
