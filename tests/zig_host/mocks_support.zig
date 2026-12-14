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
    esp_hosted: *std.Build.Dependency,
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
    for (paths.common_include_dirs) |dir| translator.addIncludePath(b.path(dir));
    for (paths.esp_hosted_include_subdirs) |sub| translator.addIncludePath(esp_hosted.path(sub));
    return translator;
}

pub fn buildTestMocksLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    esp_hosted: *std.Build.Dependency,
) *std.Build.Step.Compile {
    const translator = makeTranslator(b, target, optimize, "ra8_test_mocks_c",
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_dma.h"
        \\#include "ra8_dmac_regs.h"
        \\#include "ra8_elc_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_dma.h"
        \\#include "ra8_fake_irq.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_fake_time.h"
        \\#include "ra8_fake_world.h"
        \\#include "ra8_fake_xspi_flash.h"
        \\#include "ra8_hw_err.h"
        \\#include "ra8_isr.h"
        \\#include "ra8_time.h"
        \\#include "ra8_xspi.h"
        \\#include "ra8_ospi_regs.h"
        \\#include "ra8_xspi_internal.h"
        \\
    , esp_hosted);

    const mod = b.createModule(.{
        .root_source_file = b.path("mocks/src/root.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("c", translator.mod);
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
    esp_hosted: *std.Build.Dependency,
    under_asan: bool,
) *std.Build.Step.Compile {
    const obj_name = if (under_asan) "ra8_fake_mmap_asan" else "ra8_fake_mmap";
    const translator = makeTranslator(b, target, optimize, obj_name,
        \\#define _GNU_SOURCE
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <sys/mman.h>
        \\#include "ra8_board_memmap.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_target_model.h"
        \\
    , esp_hosted);

    const mod = b.createModule(.{
        .root_source_file = b.path("mocks/src/ra8_fake_mmap.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("c", translator.mod);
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
    esp_hosted: *std.Build.Dependency,
    ra8_zig_levelx: *std.Build.Dependency,
) *std.Build.Step.Compile {
    const translator = makeTranslator(b, target, optimize, "lx_nor_fake_ram_c",
        \\#include "lx_api.h"
        \\#include "lx_nor_fake_ram.h"
        \\
    , esp_hosted);
    translator.defineCMacro("LX_STANDALONE_ENABLE", "1");
    translator.addIncludePath(ra8_zig_levelx.namedWriteFiles("lx_headers").getDirectory());

    const mod = b.createModule(.{
        .root_source_file = b.path("mocks/src/lx_nor_fake_ram.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("c", translator.mod);
    mod.pic = true;

    const lib = b.addLibrary(.{
        .name = "lx_nor_fake_ram",
        .linkage = .static,
        .root_module = mod,
    });
    lib.bundle_compiler_rt = true;
    return lib;
}

pub fn buildC6ModelLib(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.Optimize,
    esp_hosted: *std.Build.Dependency,
    protobuf_c: *std.Build.Dependency,
) *std.Build.Step.Compile {
    const translator = makeTranslator(b, target, optimize, "ra8_c6_model_c",
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_c6_model.h"
        \\#include "ra8_c6link.h"
        \\#include "ra8_c6link_internal.h"
        \\#include "ra8_c6link_wifi.h"
        \\#include "ra8_err.h"
        \\
    , esp_hosted);
    translator.addIncludePath(b.path("../libs/ra8_c6link/inc"));
    translator.addIncludePath(b.path("../libs/ra8_c6link/src"));
    translator.addIncludePath(protobuf_c.path("."));

    const mod = b.createModule(.{
        .root_source_file = b.path("mocks/src/ra8_c6_model.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("c", translator.mod);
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
    esp_hosted: *std.Build.Dependency,
    protobuf_c: *std.Build.Dependency,
) *std.Build.Step.Compile {
    const translator = makeTranslator(b, target, optimize, "ra8_support_c6link_model_c",
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_c6_model.h"
        \\#include "ra8_c6link.h"
        \\#include "ra8_c6link_model_test_internal.h"
        \\#include "ra8_c6link_wifi.h"
        \\#include "ra8_err.h"
        \\
    , esp_hosted);
    translator.addIncludePath(b.path("../libs/ra8_c6link/inc"));
    translator.addIncludePath(b.path("../libs/ra8_c6link/src"));
    translator.addIncludePath(protobuf_c.path("."));

    const mod = b.createModule(.{
        .root_source_file = b.path("support/zig/ra8_c6link_model_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("c", translator.mod);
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
    esp_hosted: *std.Build.Dependency,
) *std.Build.Step.Compile {
    const translator = makeTranslator(b, target, optimize, "ra8_support_fw_os_c",
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "fw_os.h"
        \\#include "fw_os_host_test.h"
        \\#include "ra8_err.h"
        \\
    , esp_hosted);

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
    esp_hosted: *std.Build.Dependency,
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
    , esp_hosted);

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
