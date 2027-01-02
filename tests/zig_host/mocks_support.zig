// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig host-test mock and support modules.

const std = @import("std");
const repo = @import("repo.zig");
const workspace = @import("../../build/workspace/all.zig");

pub fn createTestMocksModule(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    fw_core_mod: *std.Build.Module,
    ra8_hal_mod: *std.Build.Module,
    ra8_regs_mod: *std.Build.Module,
) *std.Build.Module {
    const mod = b.createModule(.{
        .root_source_file = repo.path(b, "mocks/src/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("fw_core", fw_core_mod);
    mod.addImport("ra8_hal", ra8_hal_mod);
    mod.addImport("ra8_regs", ra8_regs_mod);
    mod.pic = true;
    return mod;
}

pub fn buildTestMocksLib(
    b: *std.Build,
    mocks_mod: *std.Build.Module,
) *std.Build.Step.Compile {
    const lib = b.addLibrary(.{
        .name = "ra8_test_mocks",
        .linkage = .static,
        .root_module = mocks_mod,
    });
    lib.bundle_compiler_rt = true;
    return lib;
}

pub fn buildFakeMmapObj(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    under_asan: bool,
) *std.Build.Step.Compile {
    const obj_name = if (under_asan) "ra8_fake_mmap_asan" else "ra8_fake_mmap";
    const opts = b.addOptions();
    opts.addOption(bool, "under_asan", under_asan);

    const mod = b.createModule(.{
        .root_source_file = repo.path(b, "mocks/src/ra8_fake_mmap.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("fake_mmap_options", opts.createModule());
    mod.pic = true;

    return b.addObject(.{
        .name = obj_name,
        .root_module = mod,
    });
}

pub fn createNorFakeRamModule(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    ra8_wear_level: workspace.Package,
) *std.Build.Module {
    const mod = b.createModule(.{
        .root_source_file = repo.path(b, "mocks/src/nor_fake_ram.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("ra8_wear_level", ra8_wear_level.module("ra8_wear_level"));
    mod.addImport("ra8_wear_level_nor", ra8_wear_level.module("ra8_wear_level_nor"));
    mod.pic = true;
    return mod;
}

pub fn createC6ModelModule(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    fw_core_mod: *std.Build.Module,
    fw_c6link_mod: *std.Build.Module,
) *std.Build.Module {
    const mod = b.createModule(.{
        .root_source_file = repo.path(b, "mocks/src/ra8_c6_model.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("fw_core", fw_core_mod);
    mod.addImport("fw_c6link", fw_c6link_mod);
    mod.pic = true;
    return mod;
}

pub fn createC6linkModelModule(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    fw_core_mod: *std.Build.Module,
    fw_c6link_mod: *std.Build.Module,
    c6_model_mod: *std.Build.Module,
) *std.Build.Module {
    const mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/ra8_c6link_model.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("fw_core", fw_core_mod);
    mod.addImport("fw_c6link", fw_c6link_mod);
    mod.addImport("ra8_c6_model", c6_model_mod);
    mod.pic = true;
    return mod;
}

pub fn createFwOsHostModule(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    fw_core_mod: *std.Build.Module,
) *std.Build.Module {
    const mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/fw_os_host.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("fw_core", fw_core_mod);
    mod.pic = true;
    return mod;
}

pub fn createFwIfFsRootModule(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    fw_core_mod: *std.Build.Module,
    fw_if_api_mod: *std.Build.Module,
    if_ra8_vfs_mod: *std.Build.Module,
) *std.Build.Module {
    const mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/fw_if_fs_root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("fw_core", fw_core_mod);
    mod.addImport("fw_if_api", fw_if_api_mod);
    mod.addImport("if_ra8_vfs", if_ra8_vfs_mod);
    mod.pic = true;
    return mod;
}
