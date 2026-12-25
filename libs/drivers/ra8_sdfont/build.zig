//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_sdfont`: installs the static ABI archive and runs
//! inline host unit tests for the policy and ABI layout modules.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");
    const sdmmc_mod = b.dependency("ra8_sdmmc_spi", .{ .target = target, .optimize = optimize }).module("ra8_sdmmc_spi");
    const fs_mod = b.dependency("fw_fs", .{ .target = target, .optimize = optimize }).module("fw_fs");

    _ = b.addModule("ra8_sdfont", .{
        .root_source_file = b.path("src/internal/root.zig"),
    });

    const library_module = b.createModule(.{
        .imports = &.{ .{ .name = "ra8_hal", .module = hal_mod }, .{ .name = "ra8_sdmmc_spi", .module = sdmmc_mod }, .{ .name = "fw_fs", .module = fs_mod } },
        .root_source_file = b.path("src/ra8_sdfont.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    const library = b.addLibrary(.{
        .name = "ra8_sdfont",
        .linkage = .static,
        .root_module = library_module,
    });
    // A cortex-m image links with -lgcc -lm; compiler_rt's libm there is
    // soft-float and would shadow newlib's hard-float one (RA8FW-943).
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    b.installArtifact(library);

    const test_step = b.step("test", "Run Zig ra8_sdfont tests");

    // The membrane and bus half reference firmware link-time seams, so host
    // unit tests cover the pure policy and ABI layout files directly.
    const test_sources = [_][]const u8{
        "src/internal/root.zig",
        "src/internal/policy.zig",
        "src/internal/abi_types.zig",
    };
    const bus_test_mod = b.createModule(.{
        .imports = &.{ .{ .name = "ra8_hal", .module = hal_mod }, .{ .name = "ra8_sdmmc_spi", .module = sdmmc_mod }, .{ .name = "fw_fs", .module = fs_mod } },
        .root_source_file = b.path("src/internal/bus.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = bus_test_mod })).step);
    const sdfont_abi_test_mod = b.createModule(.{
        .imports = &.{ .{ .name = "ra8_hal", .module = hal_mod }, .{ .name = "ra8_sdmmc_spi", .module = sdmmc_mod }, .{ .name = "fw_fs", .module = fs_mod } },
        .root_source_file = b.path("src/ra8_sdfont.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = sdfont_abi_test_mod })).step);

    for (test_sources) |source| {
        const test_module = b.createModule(.{
            .root_source_file = b.path(source),
            .target = target,
            .optimize = optimize,
        });
        const tests = b.addTest(.{ .root_module = test_module });
        test_step.dependOn(&b.addRunArtifact(tests).step);
    }
}
