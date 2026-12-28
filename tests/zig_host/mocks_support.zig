// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig implementations of host-test mock and support libraries.
//!
//! Replaces the C sources previously under `tests/mocks/src/` (10 mock/fake
//! modules) and `tests/support/src/` (4 shared support modules) behind their
//! unchanged C ABI headers in `tests/mocks/inc/` and `tests/support/inc/`.

const std = @import("std");
const repo = @import("repo.zig");
const workspace = @import("../../build/workspace/all.zig");
pub fn createHalMocksApiModuleWithFwCore(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    fw_core_mod: *std.Build.Module,
    ra8_regs_mod: *std.Build.Module,
) *std.Build.Module {
    const host_common_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/host_common_api.zig"),
        .target = target,
        .optimize = optimize,
    });
    host_common_mod.addImport("fw_core", fw_core_mod);
    host_common_mod.addImport("ra8_regs", ra8_regs_mod);
    const common_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/hal_mocks_api.zig"),
        .target = target,
        .optimize = optimize,
    });
    common_mod.addImport("fw_core", fw_core_mod);
    common_mod.addImport("ra8_regs", ra8_regs_mod);
    common_mod.addImport("host_common_api", host_common_mod);
    return common_mod;
}

pub fn createHalMocksApiModule(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
) *std.Build.Module {
    const fw_core_mod = workspace.dependency(b, "fw_core", .{
        .target = target,
        .optimize = optimize,
    }).module("fw_core");
    const ra8_regs_mod = workspace.dependency(b, "ra8_hal", .{
        .target = target,
        .optimize = optimize,
    }).module("ra8_regs");
    return createHalMocksApiModuleWithFwCore(b, target, optimize, fw_core_mod, ra8_regs_mod);
}

fn mocksSrcApiModule(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    c6proto: workspace.Package,
) *std.Build.Module {
    const common_mod = createHalMocksApiModule(b, target, optimize);
    const ra8_regs_mod = workspace.dependency(b, "ra8_hal", .{
        .target = target,
        .optimize = optimize,
    }).module("ra8_regs");
    const rpc_types_mod = c6proto.module("rpc_types");
    const compat_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/mocks_src_api.zig"),
        .target = target,
        .optimize = optimize,
    });
    compat_mod.addImport("hal_mocks_api", common_mod);
    compat_mod.addImport("ra8_regs", ra8_regs_mod);
    compat_mod.addImport("rpc_types", rpc_types_mod);
    compat_mod.addImport("fw_c6link", workspace.dependency(b, "fw_c6link", .{ .target = target, .optimize = optimize }).module("fw_c6link"));
    return compat_mod;
}

pub fn buildTestMocksLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    c6proto: workspace.Package,
) *std.Build.Step.Compile {
    const mod = b.createModule(.{
        .root_source_file = repo.path(b, "mocks/src/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("mocks_src_api", mocksSrcApiModule(b, target, optimize, c6proto));
    mod.pic = true;

    const lib = b.addLibrary(.{
        .name = "ra8_test_mocks",
        .linkage = .static,
        .root_module = mod,
    });
    lib.bundle_compiler_rt = true;
    return lib;
}

pub fn buildFakeMmapObj(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    c6proto: workspace.Package,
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
    mod.addImport("mocks_src_api", mocksSrcApiModule(b, target, optimize, c6proto));
    mod.addImport("fake_mmap_options", opts.createModule());
    mod.pic = true;

    return b.addObject(.{
        .name = obj_name,
        .root_module = mod,
    });
}

pub fn buildLxNorFakeRamLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    c6proto: workspace.Package,
    ra8_wear_level: workspace.Package,
) *std.Build.Step.Compile {
    _ = c6proto;
    const lx_abi_mod = b.createModule(.{
        .root_source_file = ra8_wear_level.path("src/lx_abi_types.zig"),
        .target = target,
        .optimize = optimize,
    });

    const mod = b.createModule(.{
        .root_source_file = repo.path(b, "mocks/src/lx_nor_fake_ram.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("lx_abi_types", lx_abi_mod);
    mod.pic = true;

    const lib = b.addLibrary(.{
        .name = "lx_nor_fake_ram",
        .linkage = .static,
        .root_module = mod,
    });
    lib.bundle_compiler_rt = true;
    return lib;
}

pub fn c6ModelApiModule(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
) *std.Build.Module {
    return b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/ra8_c6_model_api.zig"),
        .target = target,
        .optimize = optimize,
    });
}

pub fn buildC6ModelLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    c6proto: workspace.Package,
) *std.Build.Step.Compile {
    const mod = b.createModule(.{
        .root_source_file = repo.path(b, "mocks/src/ra8_c6_model.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("mocks_src_api", mocksSrcApiModule(b, target, optimize, c6proto));
    mod.addImport("c6_model_api", c6ModelApiModule(b, target, optimize));
    mod.addImport("ra8_c6proto", c6proto.module("ra8_c6proto"));
    mod.pic = true;

    const lib = b.addLibrary(.{
        .name = "ra8_c6_model",
        .linkage = .static,
        .root_module = mod,
    });
    lib.bundle_compiler_rt = true;
    return lib;
}

fn supportApiModule(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
) *std.Build.Module {
    const fw_core_mod = workspace.dependency(b, "fw_core", .{
        .target = target,
        .optimize = optimize,
    }).module("fw_core");
    const ra8_regs_mod = workspace.dependency(b, "ra8_hal", .{
        .target = target,
        .optimize = optimize,
    }).module("ra8_regs");
    const host_common_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/host_common_api.zig"),
        .target = target,
        .optimize = optimize,
    });
    host_common_mod.addImport("fw_core", fw_core_mod);
    host_common_mod.addImport("ra8_regs", ra8_regs_mod);

    const compat_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/support_api.zig"),
        .target = target,
        .optimize = optimize,
    });
    compat_mod.addImport("host_common_api", host_common_mod);
    compat_mod.addImport("fw_c6link", workspace.dependency(b, "fw_c6link", .{ .target = target, .optimize = optimize }).module("fw_c6link"));
    return compat_mod;
}

pub fn buildSupportC6linkModelLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    c6proto: workspace.Package,
) *std.Build.Step.Compile {
    _ = c6proto;
    const mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/ra8_c6link_model.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("support_api", supportApiModule(b, target, optimize));
    mod.addImport("c6_model_api", c6ModelApiModule(b, target, optimize));
    mod.pic = true;

    const lib = b.addLibrary(.{
        .name = "ra8_support_c6link_model",
        .linkage = .static,
        .root_module = mod,
    });
    lib.bundle_compiler_rt = true;
    return lib;
}

pub fn buildSupportFwOsLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    c6proto: workspace.Package,
) *std.Build.Step.Compile {
    _ = c6proto;
    const mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/fw_os_host.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("support_api", supportApiModule(b, target, optimize));
    mod.pic = true;

    const lib = b.addLibrary(.{
        .name = "ra8_support_fw_os",
        .linkage = .static,
        .root_module = mod,
    });
    lib.bundle_compiler_rt = true;
    return lib;
}

pub fn buildSupportFwIfFsLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    c6proto: workspace.Package,
) *std.Build.Step.Compile {
    _ = c6proto;
    const mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/fw_if_fs_root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("support_api", supportApiModule(b, target, optimize));
    mod.pic = true;

    const lib = b.addLibrary(.{
        .name = "ra8_support_fw_if_fs",
        .linkage = .static,
        .root_module = mod,
    });
    lib.bundle_compiler_rt = true;
    return lib;
}
