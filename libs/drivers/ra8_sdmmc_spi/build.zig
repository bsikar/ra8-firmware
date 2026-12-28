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

    const abi_module = b.createModule(.{
        .imports = test_imports,
        .root_source_file = b.path("src/sdmmc_spi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);
    abi_test_module.addImport("test_fw_core", test_core_mod);
    abi_test_module.addImport("test_ra8_hal", test_hal_mod);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const driver_test_module = b.createModule(.{
        .root_source_file = b.path("tests/driver.zig"),
        .target = target,
        .optimize = optimize,
    });
    driver_test_module.addImport("abi", abi_module);
    driver_test_module.addImport("test_fw_core", test_core_mod);
    driver_test_module.addImport("test_ra8_hal", test_hal_mod);
    const driver_tests = b.addTest(.{ .root_module = driver_test_module });

    const internal_test_module = b.createModule(.{
        .root_source_file = b.path("tests/internal.zig"),
        .target = target,
        .optimize = optimize,
    });
    internal_test_module.addImport("abi", abi_module);
    internal_test_module.addImport("test_fw_core", test_core_mod);
    internal_test_module.addImport("test_ra8_hal", test_hal_mod);
    const internal_tests = b.addTest(.{ .root_module = internal_test_module });

    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const run_driver_tests = b.addRunArtifact(driver_tests);
    const test_step = b.step("test", "Run Zig ra8_sdmmc_spi tests");
    test_step.dependOn(&run_internal_tests.step);
    const sdmmc_inline_mod = b.createModule(.{
        .imports = test_imports,
        .root_source_file = b.path("src/sdmmc_spi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const sdmmc_inline_tests = b.addTest(.{ .root_module = sdmmc_inline_mod });
    test_step.dependOn(&b.addRunArtifact(sdmmc_inline_tests).step);
    test_step.dependOn(&run_abi_tests.step);
    test_step.dependOn(&run_driver_tests.step);
}
