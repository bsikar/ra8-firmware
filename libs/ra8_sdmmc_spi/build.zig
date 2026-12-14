//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the Zig implementation of the SPI-mode SD card driver
//! core (`ra8_sdmmc_spi`). CMake consumes the installed static library
//! through the unchanged `inc/ra8_sdmmc_spi.h` C ABI and the module-private
//! `src/ra8_sdmmc_spi_internal.h`, which the still-C block-I/O translation
//! unit uses to reach the state object and the helpers exported here.
//!
//! No build options: every byte exchange goes through a caller-supplied
//! transport, so nothing is configured at compile time.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("ra8_core", .{ .target = target, .optimize = optimize }).module("ra8_core");
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");
    _ = b.addModule("ra8_sdmmc_spi", .{
        .root_source_file = b.path("src/ra8_sdmmc_spi.zig"),
        .target = target,
        .optimize = optimize,
    });

    const library_module = b.createModule(.{
        .imports = &.{ .{ .name = "ra8_core", .module = core_mod }, .{ .name = "ra8_hal", .module = hal_mod } },
        .root_source_file = b.path("src/ra8_sdmmc_spi_abi.zig"),
        .target = target,
        .optimize = optimize,
    });

    const library = b.addLibrary(.{
        .name = "ra8_sdmmc_spi",
        .linkage = .static,
        .root_module = library_module,
    });
    // CMake links this archive with the system linker, so it must carry the
    // Zig runtime helpers itself.  The host ABI fixtures also consume it from
    // PIE executables.
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    b.installArtifact(library);

    const abi_module = b.createModule(.{
        .imports = &.{ .{ .name = "ra8_core", .module = core_mod }, .{ .name = "ra8_hal", .module = hal_mod } },
        .root_source_file = b.path("src/ra8_sdmmc_spi_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const driver_test_module = b.createModule(.{
        .root_source_file = b.path("tests/driver_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    driver_test_module.addImport("abi", abi_module);
    const driver_tests = b.addTest(.{ .root_module = driver_test_module });

    const internal_test_module = b.createModule(.{
        .root_source_file = b.path("tests/internal_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    internal_test_module.addImport("abi", abi_module);
    const internal_tests = b.addTest(.{ .root_module = internal_test_module });

    const run_internal_tests = b.addRunArtifact(internal_tests);
    const run_abi_tests = b.addRunArtifact(abi_tests);
    const run_driver_tests = b.addRunArtifact(driver_tests);
    const test_step = b.step("test", "Run Zig ra8_sdmmc_spi tests");
    test_step.dependOn(&run_internal_tests.step);
    test_step.dependOn(&run_abi_tests.step);
    test_step.dependOn(&run_driver_tests.step);
}
