// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig implementations of host-test mock and support libraries.
//!
//! Replaces the C sources previously under `tests/mocks/src/` (10 mock/fake
//! modules) and `tests/support/src/` (4 shared support modules) behind their
//! unchanged C ABI headers in `tests/mocks/inc/` and `tests/support/inc/`.

const std = @import("std");
const Translator = @import("translate_c").Translator;
const paths = @import("paths.zig");

fn makeTranslator(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    name: []const u8,
    header_source: []const u8,
    c6proto: *std.Build.Dependency,
) Translator {
    const wf = b.addWriteFiles();
    const hdr = wf.add(b.fmt("zig_{s}_c_api.h", .{name}), header_source);
    const translator: Translator = .init(b.dependency("translate_c", .{}), .{
        .c_source_file = hdr,
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .default_init = true,
    });
    translator.defineCMacro("RA8_OFF_TARGET", "1");
    translator.defineCMacro("UNIT_TEST", "1");
    translator.defineCMacro("static_assert", "_Static_assert");
    translator.defineCMacro("alignas", "_Alignas");
    translator.defineCMacro("alignof", "_Alignof");
    translator.defineCMacro("nullptr", "((void*)0)");
    for (paths.test_shared_include_dirs) |dir| translator.addIncludePath(b.path(dir));
    paths.addTranslatorCommonIncludes(b, &translator);
    paths.addC6ProtoIncludes(&translator, c6proto);
    return translator;
}

pub fn createHalMocksCommonCompatModuleWithFwCore(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    fw_core_mod: *std.Build.Module,
) *std.Build.Module {
    const soc_ra8_mod = b.dependency("soc_ra8", .{}).module("soc_ra8");
    const common_mod = b.createModule(.{
        .root_source_file = b.path("support/zig/hal_mocks_common_compat.zig"),
        .target = target,
        .optimize = optimize,
    });
    common_mod.addImport("fw_core", fw_core_mod);
    common_mod.addImport("soc_ra8", soc_ra8_mod);
    return common_mod;
}

pub fn createHalMocksCommonCompatModule(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
) *std.Build.Module {
    const fw_core_mod = b.dependency("fw_core", .{
        .target = target,
        .optimize = optimize,
    }).module("fw_core");
    return createHalMocksCommonCompatModuleWithFwCore(b, target, optimize, fw_core_mod);
}

fn mocksSrcCompatModule(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    c6proto: *std.Build.Dependency,
) *std.Build.Module {
    const common_mod = createHalMocksCommonCompatModule(b, target, optimize);
    const soc_ra8_mod = b.dependency("soc_ra8", .{}).module("soc_ra8");
    const rpc_types_mod = b.createModule(.{
        .root_source_file = c6proto.path("src/rpc_compat_types.zig"),
        .target = target,
        .optimize = optimize,
    });
    const compat_mod = b.createModule(.{
        .root_source_file = b.path("support/zig/mocks_src_compat.zig"),
        .target = target,
        .optimize = optimize,
    });
    compat_mod.addImport("hal_mocks_common_compat", common_mod);
    compat_mod.addImport("soc_ra8", soc_ra8_mod);
    compat_mod.addImport("rpc_compat_types", rpc_types_mod);
    return compat_mod;
}

pub fn buildTestMocksLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    c6proto: *std.Build.Dependency,
) *std.Build.Step.Compile {
    const mod = b.createModule(.{
        .root_source_file = b.path("mocks/src/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("mocks_src_compat", mocksSrcCompatModule(b, target, optimize, c6proto));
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
    c6proto: *std.Build.Dependency,
    under_asan: bool,
) *std.Build.Step.Compile {
    const obj_name = if (under_asan) "ra8_fake_mmap_asan" else "ra8_fake_mmap";
    const opts = b.addOptions();
    opts.addOption(bool, "under_asan", under_asan);

    const mod = b.createModule(.{
        .root_source_file = b.path("mocks/src/ra8_fake_mmap.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("mocks_src_compat", mocksSrcCompatModule(b, target, optimize, c6proto));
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
    c6proto: *std.Build.Dependency,
    ra8_levelx: *std.Build.Dependency,
) *std.Build.Step.Compile {
    _ = c6proto;
    const lx_abi_mod = b.createModule(.{
        .root_source_file = ra8_levelx.path("src/lx_abi_types.zig"),
        .target = target,
        .optimize = optimize,
    });

    const mod = b.createModule(.{
        .root_source_file = b.path("mocks/src/lx_nor_fake_ram.zig"),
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
        .root_source_file = b.path("support/zig/ra8_c6_model_api.zig"),
        .target = target,
        .optimize = optimize,
    });
}

pub fn buildC6ModelLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    c6proto: *std.Build.Dependency,
) *std.Build.Step.Compile {
    const mod = b.createModule(.{
        .root_source_file = b.path("mocks/src/ra8_c6_model.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("mocks_src_compat", mocksSrcCompatModule(b, target, optimize, c6proto));
    mod.addImport("c6_model_api", c6ModelApiModule(b, target, optimize));
    mod.pic = true;

    const lib = b.addLibrary(.{
        .name = "ra8_c6_model",
        .linkage = .static,
        .root_module = mod,
    });
    lib.bundle_compiler_rt = true;
    return lib;
}

pub fn buildSupportC6linkModelLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    c6proto: *std.Build.Dependency,
) *std.Build.Step.Compile {
    const translator = makeTranslator(b, target, optimize, "ra8_support_c6link_model_c",
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "fw_c6link.h"
        \\#include "fw_c6link_wifi.h"
        \\#include "ra8_err.h"
        \\
    , c6proto);
    translator.addIncludePath(b.path("../libs/fw_c6link/inc"));
    translator.addIncludePath(b.path("../libs/fw_c6link/src"));

    const mod = b.createModule(.{
        .root_source_file = b.path("support/zig/ra8_c6link_model_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("c", translator.mod);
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
    c6proto: *std.Build.Dependency,
) *std.Build.Step.Compile {
    const translator = makeTranslator(b, target, optimize, "ra8_support_fw_os_c",
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "fw_os.h"
        \\#include "fw_os_host_test.h"
        \\#include "ra8_err.h"
        \\
    , c6proto);

    const mod = b.createModule(.{
        .root_source_file = b.path("support/zig/fw_os_host_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("c", translator.mod);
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
    c6proto: *std.Build.Dependency,
) *std.Build.Step.Compile {
    const translator = makeTranslator(b, target, optimize, "ra8_support_fw_if_fs_c",
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "fw_if_fs.h"
        \\#include "fw_if_fs_backend.h"
        \\#include "fw_if_fs_contract_test.h"
        \\#include "fw_if_fs_cursor_test.h"
        \\#include "fw_if_fs_ra8_vfs.h"
        \\#include "ra8_err.h"
        \\
    , c6proto);

    const mod = b.createModule(.{
        .root_source_file = b.path("support/zig/fw_if_fs_root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("c", translator.mod);
    mod.pic = true;

    const lib = b.addLibrary(.{
        .name = "ra8_support_fw_if_fs",
        .linkage = .static,
        .root_module = mod,
    });
    lib.bundle_compiler_rt = true;
    return lib;
}
