//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig package for first-party NOR/NAND flash
//! wear-leveling block storage (`ra8_levelx`, `RA8FW-1611`).
//!
//! Exports:
//! - Zig module `ra8_levelx` (`src/root.zig`)
//! - Static library `libra8_levelx.a` (`src/c_abi.zig`)
//! - Static library `libra8_levelx_lx.a` (`src/lx_compat.zig`)
//! - Static library `libra8_lx_fs_backend.a` (`src/lx_fs_backend.zig`)
//! - Host simulation, port, & torn-write fault-injection tests (`zig build test`)

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

fn addTests(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    core_mod: *std.Build.Module,
    abi_mod: *std.Build.Module,
    fw_core_mod: *std.Build.Module,
    fw_fs_mod: *std.Build.Module,
    xspi_drv_obj: *std.Build.Step.Compile,
) void {
    const test_step = b.step("test", "Run ra8_levelx unit, simulation, and fault-injection tests");
    test_step.dependOn(&xspi_drv_obj.step);

    const test_files = [_][]const u8{
        "tests/nor_test.zig",
        "tests/nand_test.zig",
        "tests/fault_test.zig",
        "tests/c_abi_test.zig",
    };

    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = core_mod })).step);

    for (test_files) |tf| {
        const tm = b.createModule(.{
            .root_source_file = b.path(tf),
            .target = target,
            .optimize = optimize,
        });
        tm.addImport("ra8_levelx", core_mod);
        tm.addImport("c_abi", abi_mod);
        const t = b.addTest(.{ .root_module = tm });
        test_step.dependOn(&b.addRunArtifact(t).step);
    }

    const pt_be = b.createModule(.{
        .root_source_file = b.path("src/lx_fs_backend.zig"),
        .target = target,
        .optimize = optimize,
    });
    pt_be.addImport("fw_core", fw_core_mod);
    pt_be.addImport("fw_fs", fw_fs_mod);
    const pt_mod = b.createModule(.{
        .root_source_file = b.path("tests/levelx_port_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    pt_mod.addImport("fw_core", fw_core_mod);
    pt_mod.addImport("fw_fs", fw_fs_mod);
    pt_mod.addImport("lx_fs_backend", pt_be);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = pt_mod })).step);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_freestanding = target.result.os.tag == .freestanding;

    const core_mod = b.addModule("ra8_levelx", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const abi_mod = b.createModule(.{
        .root_source_file = b.path("src/c_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_mod.addImport("ra8_levelx", core_mod);

    const lib = b.addLibrary(.{
        .name = "ra8_levelx",
        .linkage = .static,
        .root_module = abi_mod,
    });
    lib.bundle_compiler_rt = !is_freestanding;
    lib.root_module.pic = true;
    b.installArtifact(lib);

    // Materialize compatibility headers from .h.in templates without adding
    // tracked first-party .h files to git (RA8FW-1561).
    const lx_headers = b.addNamedWriteFiles("lx_headers");
    _ = lx_headers.addCopyFile(b.path("inc/lx_api.h.in"), "lx_api.h");
    _ = lx_headers.addCopyFile(b.path("inc/lx_fs_backend.h.in"), "lx_fs_backend.h");
    _ = lx_headers.addCopyFile(b.path("inc/lx_nor_driver_ra8_xspi.h.in"), "lx_nor_driver_ra8_xspi.h");

    const lx_mod = b.createModule(.{
        .root_source_file = b.path("src/lx_compat.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    lx_mod.addImport("ra8_levelx", core_mod);
    const lx_lib = b.addLibrary(.{
        .name = "ra8_levelx_lx",
        .linkage = .static,
        .root_module = lx_mod,
    });
    lx_lib.bundle_compiler_rt = !is_freestanding;
    lx_lib.link_function_sections = true;
    lx_lib.link_data_sections = true;
    b.installArtifact(lx_lib);

    const fw_core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const fw_fs_mod = b.dependency("fw_fs", .{ .target = target, .optimize = optimize }).module("fw_fs");
    const ra8_hal_mod = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize }).module("ra8_hal");
    const soc_ra8_mod = b.dependency("soc_ra8", .{ .target = target, .optimize = optimize }).module("soc_ra8");

    const fs_mod = b.createModule(.{
        .root_source_file = b.path("src/lx_fs_backend.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    fs_mod.addImport("fw_core", fw_core_mod);
    fs_mod.addImport("fw_fs", fw_fs_mod);
    const fs_lib = b.addLibrary(.{
        .name = "ra8_lx_fs_backend",
        .linkage = .static,
        .root_module = fs_mod,
    });
    fs_lib.bundle_compiler_rt = !is_freestanding;
    fs_lib.link_function_sections = true;
    fs_lib.link_data_sections = true;
    b.installArtifact(fs_lib);

    const xspi_drv_mod = b.createModule(.{
        .root_source_file = b.path("src/lx_nor_driver_ra8_xspi.zig"),
        .target = target,
        .optimize = optimize,
    });
    xspi_drv_mod.addImport("fw_core", fw_core_mod);
    xspi_drv_mod.addImport("ra8_hal", ra8_hal_mod);
    xspi_drv_mod.addImport("soc_ra8", soc_ra8_mod);
    const xspi_drv_obj = b.addObject(.{
        .name = "ra8_lx_nor_driver_ra8_xspi_check",
        .root_module = xspi_drv_mod,
    });

    addTests(b, target, optimize, core_mod, abi_mod, fw_core_mod, fw_fs_mod, xspi_drv_obj);
}
