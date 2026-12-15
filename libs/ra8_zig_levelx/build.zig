//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 package for first-party NOR/NAND flash
//! wear-leveling block storage (`ra8_zig_levelx`, `RA8FW-1611`).
//!
//! Exports:
//! - Zig module `ra8_zig_levelx` (`src/root.zig`)
//! - Static library `libra8_zig_levelx.a` (`src/c_abi.zig`, header `inc/ra8_zig_levelx.h`)
//! - Static library `libra8_zig_levelx_lx.a` (`src/lx_compat.zig`, generated `lx_api.h`)
//! - Static library `libra8_lx_fs_backend.a` (`src/lx_fs_backend.zig`)
//! - Host simulation, port, & torn-write fault-injection tests (`zig build test`)

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_freestanding = target.result.os.tag == .freestanding;

    const core_mod = b.addModule("ra8_zig_levelx", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const abi_mod = b.createModule(.{
        .root_source_file = b.path("src/c_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_mod.addImport("ra8_zig_levelx", core_mod);

    const lib = b.addLibrary(.{
        .name = "ra8_zig_levelx",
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
    lx_mod.addImport("ra8_zig_levelx", core_mod);
    const lx_lib = b.addLibrary(.{
        .name = "ra8_zig_levelx_lx",
        .linkage = .static,
        .root_module = lx_mod,
    });
    lx_lib.bundle_compiler_rt = !is_freestanding;
    lx_lib.link_function_sections = true;
    lx_lib.link_data_sections = true;
    b.installArtifact(lx_lib);

    if (!is_freestanding) {
        if (b.lazyImport(@This(), "translate_c")) |translate_c| {
            if (b.lazyDependency("translate_c", .{})) |tc_dep| {
                const fs_hdr = b.addWriteFiles().add("lx_fs_backend_c.h",
                    \\#include "lx_fs_backend.h"
                    \\#include "ra8_log.h"
                    \\
                );
                const t: translate_c.Translator = .init(tc_dep, .{
                    .c_source_file = fs_hdr,
                    .target = target,
                    .optimize = optimize,
                    .link_libc = true,
                    .default_init = true,
                });
                t.defineCMacro("LX_STANDALONE_ENABLE", "1");
                t.defineCMacro("RA8_OFF_TARGET", "1");
                t.defineCMacro("static_assert", "_Static_assert");
                t.defineCMacro("alignas", "_Alignas");
                t.defineCMacro("alignof", "_Alignof");
                t.defineCMacro("nullptr", "((void*)0)");
                t.addIncludePath(lx_headers.getDirectory());
                t.addIncludePath(b.path("../../libs/ra8_fs/inc"));
                t.addIncludePath(b.path("../../libs/ra8_core/inc"));

                const fs_mod = b.createModule(.{
                    .root_source_file = b.path("src/lx_fs_backend.zig"),
                    .target = target,
                    .optimize = optimize,
                    .pic = true,
                });
                fs_mod.addImport("c", t.mod);
                const fs_lib = b.addLibrary(.{
                    .name = "ra8_lx_fs_backend",
                    .linkage = .static,
                    .root_module = fs_mod,
                });
                fs_lib.bundle_compiler_rt = true;
                fs_lib.link_function_sections = true;
                fs_lib.link_data_sections = true;
                b.installArtifact(fs_lib);
            }
        }
    }

    const test_step = b.step("test", "Run ra8_zig_levelx unit, simulation, and fault-injection tests");
    const test_files = [_][]const u8{
        "tests/core_test.zig",
        "tests/nor_test.zig",
        "tests/nand_test.zig",
        "tests/fault_test.zig",
        "tests/c_abi_test.zig",
    };

    for (test_files) |tf| {
        const tm = b.createModule(.{
            .root_source_file = b.path(tf),
            .target = target,
            .optimize = optimize,
        });
        tm.addImport("ra8_zig_levelx", core_mod);
        tm.addImport("c_abi", abi_mod);
        const t = b.addTest(.{ .root_module = tm });
        test_step.dependOn(&b.addRunArtifact(t).step);
    }

    if (b.lazyImport(@This(), "translate_c")) |translate_c| {
        if (b.lazyDependency("translate_c", .{})) |tc_dep| {
            const pt_hdr = b.addWriteFiles().add("lx_fs_backend_port_test_c.h",
                \\#include "lx_fs_backend.h"
                \\#include "ra8_log.h"
                \\
            );
            const pt_t: translate_c.Translator = .init(tc_dep, .{
                .c_source_file = pt_hdr,
                .target = target,
                .optimize = optimize,
                .link_libc = true,
                .default_init = true,
            });
            pt_t.defineCMacro("LX_STANDALONE_ENABLE", "1");
            pt_t.defineCMacro("RA8_OFF_TARGET", "1");
            pt_t.defineCMacro("static_assert", "_Static_assert");
            pt_t.defineCMacro("alignas", "_Alignas");
            pt_t.defineCMacro("alignof", "_Alignof");
            pt_t.defineCMacro("nullptr", "((void*)0)");
            pt_t.addIncludePath(lx_headers.getDirectory());
            pt_t.addIncludePath(b.path("../../libs/ra8_fs/inc"));
            pt_t.addIncludePath(b.path("../../libs/ra8_core/inc"));

            const pt_be = b.createModule(.{
                .root_source_file = b.path("src/lx_fs_backend.zig"),
                .target = target,
                .optimize = optimize,
            });
            pt_be.addImport("c", pt_t.mod);
            const pt_mod = b.createModule(.{
                .root_source_file = b.path("tests/levelx_port_test.zig"),
                .target = target,
                .optimize = optimize,
            });
            pt_mod.addImport("c", pt_t.mod);
            pt_mod.addImport("lx_fs_backend", pt_be);
            test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = pt_mod })).step);
        }
    }
}
