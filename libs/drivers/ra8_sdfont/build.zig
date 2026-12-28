//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_sdfont`: pure-Zig SD font loader module (no static archive).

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

    const root_mod = b.addModule("ra8_sdfont", .{
        .imports = &.{
            .{ .name = "ra8_hal", .module = hal_mod },
            .{ .name = "ra8_sdmmc_spi", .module = sdmmc_mod },
            .{ .name = "fw_fs", .module = fs_mod },
        },
        .root_source_file = b.path("src/ra8_sdfont.zig"),
        .target = target,
        .optimize = optimize,
    });

    const test_step = b.step("test", "Run Zig ra8_sdfont tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = root_mod })).step);

    const bus_test_mod = b.createModule(.{
        .imports = &.{
            .{ .name = "ra8_hal", .module = hal_mod },
            .{ .name = "ra8_sdmmc_spi", .module = sdmmc_mod },
            .{ .name = "fw_fs", .module = fs_mod },
        },
        .root_source_file = b.path("src/internal/bus.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = bus_test_mod })).step);

    for ([_][]const u8{
        "src/internal/root.zig",
        "src/internal/policy.zig",
        "src/internal/abi_types.zig",
    }) |source| {
        const test_module = b.createModule(.{
            .root_source_file = b.path(source),
            .target = target,
            .optimize = optimize,
        });
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = test_module })).step);
    }
}
