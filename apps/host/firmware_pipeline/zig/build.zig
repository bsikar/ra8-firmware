//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

fn translateHeaders(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    core_include_dir: std.Build.LazyPath,
    name: []const u8,
    includes: []const u8,
) *std.Build.Module {
    const header = b.addWriteFiles().add(name, includes);
    const translator: Translator = .init(b.dependency("translate_c", .{}), .{
        .c_source_file = header,
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    translator.defineCMacro("static_assert", "_Static_assert");
    translator.defineCMacro("alignof", "_Alignof");
    translator.addIncludePath(b.path("../inc"));
    translator.addIncludePath(b.path("../src"));
    translator.addIncludePath(core_include_dir);
    return translator.mod;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    const optimize = b.standardOptimizeOption(.{});
    const core_include_dir = b.dependency("ra8_core", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_core_zig").getEmittedIncludeTree();

    const adapter = b.createModule(.{
        .root_source_file = b.path("src/adapter.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    const firmware_pipeline_h = translateHeaders(b, target, optimize, core_include_dir, "firmware_pipeline_c.h",
        \\#include "firmware_pipeline.h"
        \\
    );
    adapter.addImport("firmware_pipeline_h", firmware_pipeline_h);
    const library = b.addLibrary(.{
        .name = "firmware_pipeline_zig",
        .linkage = .static,
        .root_module = adapter,
    });
    library.bundle_compiler_rt = true;
    const install_library = b.addInstallArtifact(library, .{});
    b.getInstallStep().dependOn(&install_library.step);
    b.step("library", "Build and install the pure Zig ABI library").dependOn(&install_library.step);

    const executable_module = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    executable_module.addImport("firmware_pipeline_main_h", translateHeaders(b, target, optimize, core_include_dir, "firmware_pipeline_main_c.h",
        \\#include "firmware_pipeline.h"
        \\#include "firmware_pipeline_io_internal.h"
        \\
    ));
    executable_module.addIncludePath(b.path("../inc"));
    executable_module.addIncludePath(b.path("../src"));
    executable_module.addIncludePath(core_include_dir);
    const executable = b.addExecutable(.{
        .name = "firmware_pipeline_zig_main",
        .root_module = executable_module,
    });
    executable.root_module.addObjectFile(library.getEmittedBin());

    const io_internal_h = translateHeaders(b, target, optimize, core_include_dir, "firmware_pipeline_io_c.h",
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "firmware_pipeline_io_internal.h"
        \\
    );
    const c_mod = b.createModule(.{
        .root_source_file = b.path("../src/c_support_root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    c_mod.link_libc = true;
    c_mod.addImport("io_c", io_internal_h);
    const c_lib = b.addLibrary(.{
        .name = "firmware_pipeline_c",
        .linkage = .static,
        .root_module = c_mod,
    });
    executable.root_module.linkLibrary(c_lib);

    const install_executable = b.addInstallArtifact(executable, .{});
    b.getInstallStep().dependOn(&install_executable.step);
    b.step("executable", "Build and install the Zig-main executable").dependOn(&install_executable.step);

    const test_module = b.createModule(.{
        .root_source_file = b.path("tests/native.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    test_module.addImport("adapter", adapter);
    const tests = b.addTest(.{ .root_module = test_module });
    const test_step = b.step("test", "Run native Zig firmware_pipeline tests");
    const run_tests = b.addRunArtifact(tests);
    ra8_build.configureHostTestRun(b, test_step, tests, run_tests);
    test_step.dependOn(&run_tests.step);
}
