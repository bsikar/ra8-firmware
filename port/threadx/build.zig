//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the Zig glue in `port/threadx`:
//! - `ra8_threadx_retune` static library (for host tests and standalone consumers)
//! - Optional ARM object artifacts (`obj/tx_systick_ready.o`,
//!   `obj/tx_systick_retune.o`, `obj/fw_os_threadx.o`) when `-Dthreadx-root=...`
//!   is passed by `cmake/threadx.cmake` or `cmake/threadx_ns.cmake`.
//! - Host unit tests (`zig build test`).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

fn addFwOsTranslator(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    threadx_root: []const u8,
    non_secure: bool,
    gcc_inc: ?[]const u8,
    libc_inc: ?[]const u8,
) *std.Build.Module {
    const header = b.addWriteFiles().add(
        "fw_os_threadx_c.h",
        "#include \"fw_os.h\"\n#include \"fw_os_threadx.h\"\n#include \"tx_api.h\"\n",
    );
    const translator: Translator = .init(b.dependency("translate_c", .{}), .{
        .c_source_file = header,
        .target = target,
        .optimize = optimize,
        .link_libc = false,
    });
    translator.defineCMacro("TX_INCLUDE_USER_DEFINE_FILE", "1");
    translator.defineCMacro("static_assert", "_Static_assert");
    if (non_secure) translator.defineCMacro("RA8_THREADX_NON_SECURE", "1");

    translator.addIncludePath(b.path("inc"));
    translator.addIncludePath(b.path("../../libs/if/inc"));
    translator.addIncludePath(b.path("../../libs/ra8_core/inc"));
    translator.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ threadx_root, "common/inc" }) });
    translator.addSystemIncludePath(.{ .cwd_relative = b.pathJoin(&.{ threadx_root, "ports/cortex_m85/gnu/inc" }) });
    if (gcc_inc) |dir| translator.addSystemIncludePath(.{ .cwd_relative = dir });
    if (libc_inc) |dir| translator.addSystemIncludePath(.{ .cwd_relative = dir });
    return translator.mod;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const threadx_root_opt = b.option(
        []const u8,
        "threadx-root",
        "Path to vendored ThreadX root (emits ARM port .o files when set)",
    );
    const non_secure = b.option(
        bool,
        "non-secure",
        "Build ThreadX port objects with RA8_THREADX_NON_SECURE=1",
    ) orelse false;
    const gcc_inc = b.option([]const u8, "gcc-inc", "Compiler builtin include dir for translate-c");
    const libc_inc = b.option([]const u8, "libc-inc", "Target newlib include dir for translate-c");

    const is_freestanding = target.result.os.tag == .freestanding;

    // 1. Host / standalone static library for SysTick retune.
    const retune_mod = b.createModule(.{
        .root_source_file = b.path("src/cortex_m85/tx_systick_retune.zig"),
        .target = target,
        .optimize = optimize,
    });
    const retune_lib = b.addLibrary(.{
        .name = "ra8_threadx_retune",
        .linkage = .static,
        .root_module = retune_mod,
    });
    retune_lib.bundle_compiler_rt = !is_freestanding;
    retune_lib.link_function_sections = true;
    retune_lib.link_data_sections = true;
    if (!is_freestanding) retune_lib.root_module.pic = true;
    retune_lib.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(retune_lib);

    // 2. When CMake requests ThreadX port objects (`-Dthreadx-root=...`), emit
    //    individual `.o` files so `libthreadx.a` / `libthreadx_ns.a` keep the
    //    exact same archive member layout and link order as before.
    if (threadx_root_opt) |tx_root| {
        const ready_obj = b.addObject(.{
            .name = "tx_systick_ready",
            .root_module = b.createModule(.{
                .root_source_file = b.path("src/cortex_m85/tx_systick_ready.zig"),
                .target = target,
                .optimize = optimize,
                .single_threaded = true,
            }),
        });
        ready_obj.bundle_compiler_rt = false;
        ready_obj.link_function_sections = true;
        ready_obj.link_data_sections = true;
        b.getInstallStep().dependOn(&b.addInstallFile(ready_obj.getEmittedBin(), "obj/tx_systick_ready.o").step);

        if (!non_secure) {
            const retune_obj = b.addObject(.{
                .name = "tx_systick_retune",
                .root_module = b.createModule(.{
                    .root_source_file = b.path("src/cortex_m85/tx_systick_retune.zig"),
                    .target = target,
                    .optimize = optimize,
                    .single_threaded = true,
                }),
            });
            retune_obj.bundle_compiler_rt = false;
            retune_obj.link_function_sections = true;
            retune_obj.link_data_sections = true;
            b.getInstallStep().dependOn(&b.addInstallFile(retune_obj.getEmittedBin(), "obj/tx_systick_retune.o").step);
        }

        const fw_os_mod = b.createModule(.{
            .root_source_file = b.path("src/fw_os_threadx.zig"),
            .target = target,
            .optimize = optimize,
            .single_threaded = true,
        });
        fw_os_mod.addImport("c", addFwOsTranslator(b, target, optimize, tx_root, non_secure, gcc_inc, libc_inc));
        const fw_os_obj = b.addObject(.{
            .name = "fw_os_threadx",
            .root_module = fw_os_mod,
        });
        fw_os_obj.bundle_compiler_rt = false;
        fw_os_obj.link_function_sections = true;
        fw_os_obj.link_data_sections = true;
        b.getInstallStep().dependOn(&b.addInstallFile(fw_os_obj.getEmittedBin(), "obj/fw_os_threadx.o").step);
    }

    // 3. Native unit tests (`zig build test`).
    const test_step = b.step("test", "Run port/threadx unit tests");
    const test_mod = b.createModule(.{
        .root_source_file = b.path("tests/threadx_port_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_mod.addImport("tx_systick_ready", b.createModule(.{
        .root_source_file = b.path("src/cortex_m85/tx_systick_ready.zig"),
        .target = target,
        .optimize = optimize,
    }));
    test_mod.addImport("tx_systick_retune", b.createModule(.{
        .root_source_file = b.path("src/cortex_m85/tx_systick_retune.zig"),
        .target = target,
        .optimize = optimize,
    }));
    const test_exe = b.addTest(.{ .root_module = test_mod });
    test_step.dependOn(&b.addRunArtifact(test_exe).step);
}
