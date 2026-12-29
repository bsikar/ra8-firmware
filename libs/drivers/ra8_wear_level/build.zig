//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig package for first-party NOR/NAND flash wear-leveling block storage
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

    const lx_mod = b.addModule("ra8_wear_level_nor", .{
        .root_source_file = b.path("src/nor_flash_api.zig"),
        .target = target,
        .optimize = optimize,
    });
    lx_mod.addImport("ra8_wear_level", core_mod);

    const fw_core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const fw_fs_mod = b.dependency("fw_fs", .{ .target = target, .optimize = optimize }).module("fw_fs");
    const ra8_hal_dep = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize });
    const ra8_hal_mod = ra8_hal_dep.module("ra8_hal");
    const ra8_regs_mod = ra8_hal_dep.module("ra8_regs");

    const fs_mod = b.addModule("ra8_lx_fs_backend", .{
        .root_source_file = b.path("src/lx_fs_backend.zig"),
        .target = target,
        .optimize = optimize,
    });
    fs_mod.addImport("ra8_wear_level", core_mod);
    fs_mod.addImport("ra8_wear_level_nor", lx_mod);
    fs_mod.addImport("fw_core", fw_core_mod);
    fs_mod.addImport("fw_fs", fw_fs_mod);

    const wl_opts = b.addOptions();
    wl_opts.addOption(bool, "has_board", false);
    const xspi_drv_mod = b.addModule("ra8_lx_xspi", .{
        .root_source_file = b.path("src/lx_nor_driver_ra8_xspi.zig"),
        .target = target,
        .optimize = optimize,
    });
    xspi_drv_mod.addOptions("wear_level_options", wl_opts);
    xspi_drv_mod.addImport("ra8_wear_level", core_mod);
    xspi_drv_mod.addImport("fw_core", fw_core_mod);
    xspi_drv_mod.addImport("ra8_hal", ra8_hal_mod);
    xspi_drv_mod.addImport("ra8_regs", ra8_regs_mod);
    const xspi_drv_obj = b.addObject(.{
        .name = "ra8_lx_nor_driver_ra8_xspi_check",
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
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = test_core_mod })).step);

    for ([_][]const u8{
        "src/types.zig",
        "src/bbt.zig",
        "src/lx_abi_types.zig",
    }) |src_path| {
        const m = b.createModule(.{
            .root_source_file = b.path(src_path),
            .target = target,
            .optimize = optimize,
        });
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = m })).step);
    }

    const abi_test_mod = b.createModule(.{
        .root_source_file = b.path("src/levelx_api.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_mod.addImport("ra8_wear_level", test_core_mod);
    abi_test_mod.addImport("sim", sim_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = abi_test_mod })).step);

    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = fs_mod })).step);
}
