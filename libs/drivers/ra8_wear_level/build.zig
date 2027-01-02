//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Zig package for NOR/NAND flash wear-leveling block storage
//! (`ra8_wear_level`, no static C-ABI archives).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const core_mod = b.addModule("ra8_wear_level", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const fw_core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const fw_fs_mod = b.dependency("fw_fs", .{ .target = target, .optimize = optimize }).module("fw_fs");
    const ra8_hal_dep = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize });
    const ra8_hal_mod = ra8_hal_dep.module("ra8_hal");
    const ra8_regs_mod = ra8_hal_dep.module("ra8_regs");

    const nor_mod = b.addModule("ra8_wear_level_nor", .{
        .root_source_file = b.path("src/nor_flash_api.zig"),
        .target = target,
        .optimize = optimize,
    });
    nor_mod.addImport("ra8_wear_level", core_mod);
    nor_mod.addImport("fw_core", fw_core_mod);

    const fs_mod = b.addModule("ra8_wear_level_fs_backend", .{
        .root_source_file = b.path("src/wear_fs_backend.zig"),
        .target = target,
        .optimize = optimize,
    });
    fs_mod.addImport("ra8_wear_level", core_mod);
    fs_mod.addImport("ra8_wear_level_nor", nor_mod);
    fs_mod.addImport("fw_core", fw_core_mod);
    fs_mod.addImport("fw_fs", fw_fs_mod);

    const xspi_drv_mod = b.addModule("ra8_wear_level_xspi", .{
        .root_source_file = b.path("src/xspi_nor_driver.zig"),
        .target = target,
        .optimize = optimize,
    });
    xspi_drv_mod.addImport("ra8_wear_level", core_mod);
    xspi_drv_mod.addImport("ra8_wear_level_nor", nor_mod);
    xspi_drv_mod.addImport("fw_core", fw_core_mod);
    xspi_drv_mod.addImport("ra8_hal", ra8_hal_mod);
    xspi_drv_mod.addImport("ra8_regs", ra8_regs_mod);
    const xspi_drv_obj = b.addObject(.{
        .name = "ra8_wear_level_xspi_check",
        .root_module = xspi_drv_mod,
    });

    const test_core_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const sim_mod = b.createModule(.{
        .root_source_file = b.path("tests/sim.zig"),
        .target = target,
        .optimize = optimize,
    });
    sim_mod.addImport("ra8_wear_level", test_core_mod);
    test_core_mod.addImport("sim", sim_mod);

    const test_step = b.step("test", "Run ra8_wear_level unit, simulation, and fault-injection tests");
    test_step.dependOn(&xspi_drv_obj.step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = xspi_drv_mod })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = nor_mod })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = test_core_mod })).step);

    for ([_][]const u8{
        "src/types.zig",
        "src/bbt.zig",
    }) |src_path| {
        const m = b.createModule(.{
            .root_source_file = b.path(src_path),
            .target = target,
            .optimize = optimize,
        });
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = m })).step);
    }

    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = fs_mod })).step);
}
