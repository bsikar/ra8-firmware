//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `port/levelx` Zig middleware glue:
//! - Host / standalone static archive `ra8_lx_fs_backend` (with `-Dstandalone=true`)
//! - CMake ARM object artifacts (`obj/lx_nor_driver_ra8_xspi.o`, `obj/lx_fs_backend.o`)
//!   when `-Dthreadx-root=...` is supplied by `port/levelx/CMakeLists.txt`
//! - Native unit tests (`zig build test`).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

const HeaderSpec = struct {
    name: []const u8,
    text: []const u8,
};

fn addTranslator(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    spec: HeaderSpec,
    levelx_root: ?[]const u8,
    threadx_root: ?[]const u8,
    standalone: bool,
    gcc_inc: ?[]const u8,
    libc_inc: ?[]const u8,
    extra_inc: []const []const u8,
) ?*std.Build.Module {
    const is_freestanding = target.result.os.tag == .freestanding;
    const header = b.addWriteFiles().add(spec.name, spec.text);
    const translator: Translator = .init(b.dependency("translate_c", .{}), .{
        .c_source_file = header,
        .target = target,
        .optimize = optimize,
        .link_libc = !is_freestanding,
    });
    translator.defineCMacro("static_assert", "_Static_assert");
    translator.defineCMacro("alignas", "_Alignas");
    translator.defineCMacro("alignof", "_Alignof");
    translator.defineCMacro("nullptr", "((void*)0)");
    if (is_freestanding) translator.defineCMacro("RA8_FREESTANDING", "1");
    if (standalone) {
        translator.defineCMacro("LX_STANDALONE_ENABLE", "1");
    } else {
        translator.defineCMacro("TX_INCLUDE_USER_DEFINE_FILE", "1");
    }

    translator.addIncludePath(b.path("inc"));
    for (extra_inc) |dir| translator.addIncludePath(b.path(dir));
    if (levelx_root) |lx_dir| {
        translator.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ lx_dir, "common/inc" }) });
    } else {
        const lx_dep = b.lazyDependency("levelx", .{}) orelse return null;
        translator.addSystemIncludePath(lx_dep.path("common/inc"));
    }
    if (!standalone) {
        const rtos_wf = b.addWriteFiles();
        for ([_][]const u8{ "tx_api.h", "tx_port.h", "tx_thread.h", "tx_timer.h", "tx_trace.h", "tx_user.h" }) |h| {
            _ = rtos_wf.addCopyFile(b.path(b.fmt("../../libs/ra8_zig_rtos/inc/{s}.in", .{h})), h);
        }
        translator.addIncludePath(rtos_wf.getDirectory());
        _ = threadx_root;
    }
    if (gcc_inc) |dir| translator.addSystemIncludePath(.{ .cwd_relative = dir });
    if (libc_inc) |dir| translator.addSystemIncludePath(.{ .cwd_relative = dir });
    return translator.mod;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const standalone = b.option(bool, "standalone", "Build with LX_STANDALONE_ENABLE=1") orelse false;
    const levelx_root = b.option([]const u8, "levelx-root", "Path to vendored LevelX package");
    const threadx_root = b.option([]const u8, "threadx-root", "Path to vendored ThreadX package (emits ARM port .o files when set)");
    const gcc_inc = b.option([]const u8, "gcc-inc", "Compiler builtin include dir for translate-c");
    const libc_inc = b.option([]const u8, "libc-inc", "Target newlib include dir for translate-c");

    const is_freestanding = target.result.os.tag == .freestanding;

    // 1. Static archive for `lx_fs_backend` (used by host tests with -Dstandalone=true).
    const fs_be_inc = [_][]const u8{
        "../../libs/ra8_fs/inc",
        "../../libs/ra8_core/inc",
    };
    const fs_be_spec = HeaderSpec{
        .name = "lx_fs_backend_c.h",
        .text = "#include \"lx_fs_backend.h\"\n#include \"ra8_log.h\"\n",
    };
    if (addTranslator(b, target, optimize, fs_be_spec, levelx_root, threadx_root, standalone or !is_freestanding, gcc_inc, libc_inc, &fs_be_inc)) |c_mod| {
        const mod = b.createModule(.{
            .root_source_file = b.path("src/lx_fs_backend.zig"),
            .target = target,
            .optimize = optimize,
            .single_threaded = is_freestanding,
        });
        mod.addImport("c", c_mod);
        const lib = b.addLibrary(.{
            .name = "ra8_lx_fs_backend",
            .linkage = .static,
            .root_module = mod,
        });
        lib.bundle_compiler_rt = !is_freestanding;
        lib.link_function_sections = true;
        lib.link_data_sections = true;
        if (!is_freestanding) lib.root_module.pic = true;
        lib.installHeadersDirectory(b.path("inc"), "", .{});
        b.installArtifact(lib);
    }

    // 2. When CMake passes `-Dthreadx-root=...`, emit both ARM port `.o` objects.
    if (threadx_root != null) {
        const xspi_inc = [_][]const u8{
            "../../libs/ra8_core/inc",
            "../../soc/ra8/inc",
            "../../libs/ra8_hal/inc",
            "../../libs/ra8_board_ek_ra8d2/inc",
            "../../arch/armv8m/inc",
            "../../arch",
            "../../libs/if/inc",
        };
        const xspi_spec = HeaderSpec{
            .name = "lx_nor_driver_ra8_xspi_c.h",
            .text =
            \\#include "lx_nor_driver_ra8_xspi.h"
            \\#include "ra8_attributes.h"
            \\#include "ra8_board_ek_ra8d2.h"
            \\#include "ra8_err.h"
            \\#include "ra8_log.h"
            \\#include "ra8_pfs_regs.h"
            \\#include "ra8_port_constants.h"
            \\#include "ra8_time.h"
            \\#include "ra8_xspi.h"
            \\
            ,
        };
        if (addTranslator(b, target, optimize, xspi_spec, levelx_root, threadx_root, false, gcc_inc, libc_inc, &xspi_inc)) |xspi_c| {
            const xspi_mod = b.createModule(.{
                .root_source_file = b.path("src/lx_nor_driver_ra8_xspi.zig"),
                .target = target,
                .optimize = optimize,
                .single_threaded = true,
            });
            xspi_mod.addImport("c", xspi_c);
            const xspi_obj = b.addObject(.{ .name = "lx_nor_driver_ra8_xspi", .root_module = xspi_mod });
            xspi_obj.bundle_compiler_rt = false;
            xspi_obj.link_function_sections = true;
            xspi_obj.link_data_sections = true;
            b.getInstallStep().dependOn(&b.addInstallFile(xspi_obj.getEmittedBin(), "obj/lx_nor_driver_ra8_xspi.o").step);
        }

        if (addTranslator(b, target, optimize, fs_be_spec, levelx_root, threadx_root, false, gcc_inc, libc_inc, &fs_be_inc)) |fs_c| {
            const fs_mod = b.createModule(.{
                .root_source_file = b.path("src/lx_fs_backend.zig"),
                .target = target,
                .optimize = optimize,
                .single_threaded = true,
            });
            fs_mod.addImport("c", fs_c);
            const fs_obj = b.addObject(.{ .name = "lx_fs_backend", .root_module = fs_mod });
            fs_obj.bundle_compiler_rt = false;
            fs_obj.link_function_sections = true;
            fs_obj.link_data_sections = true;
            b.getInstallStep().dependOn(&b.addInstallFile(fs_obj.getEmittedBin(), "obj/lx_fs_backend.o").step);
        }
    }

    // 3. Native unit tests (`zig build test`).
    const test_step = b.step("test", "Run port/levelx unit tests");
    if (addTranslator(b, target, optimize, fs_be_spec, levelx_root, null, true, null, null, &fs_be_inc)) |test_c| {
        const test_mod = b.createModule(.{
            .root_source_file = b.path("tests/levelx_port_test.zig"),
            .target = target,
            .optimize = optimize,
        });
        test_mod.addImport("c", test_c);
        const fs_be_mod = b.createModule(.{
            .root_source_file = b.path("src/lx_fs_backend.zig"),
            .target = target,
            .optimize = optimize,
        });
        fs_be_mod.addImport("c", test_c);
        test_mod.addImport("lx_fs_backend", fs_be_mod);
        const test_exe = b.addTest(.{ .root_module = test_mod });
        test_step.dependOn(&b.addRunArtifact(test_exe).step);
    }
}
