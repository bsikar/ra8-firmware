//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! tools/reader_vmem -- pure Zig host build of the page-cache trace driver.
//! Drives the real `ra8_vmem`/`ra8_vsource` archive over a synthetic book read
//! and publishes an atomic trace for `cache_bench`.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

const vmem_c_header =
    \\#include <stddef.h>
    \\#include <stdint.h>
    \\#include "ra8_attributes.h"
    \\#include "ra8_err.h"
    \\#include "ra8_vmem.h"
    \\#include "ra8_vsource.h"
    \\
;

fn translateVmemHeaders(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    core_include_dir: std.Build.LazyPath,
    mem_include_dir: std.Build.LazyPath,
) *std.Build.Module {
    const header = b.addWriteFiles().add("reader_vmem_c.h", vmem_c_header);
    const translator: Translator = .init(b.dependency("translate_c", .{}), .{
        .c_source_file = header,
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    translator.addIncludePath(core_include_dir);
    translator.addIncludePath(mem_include_dir);
    return translator.mod;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    const optimize = b.standardOptimizeOption(.{ .preferred_optimize_mode = .ReleaseFast });

    const core_lib = b.dependency("ra8_core", .{ .target = target, .optimize = optimize }).artifact("ra8_core");
    const core_zig_lib = b.dependency("ra8_core", .{ .target = target, .optimize = optimize }).artifact("ra8_core_zig");
    const mem_lib = b.dependency("ra8_mem", .{ .target = target, .optimize = optimize }).artifact("ra8_mem");

    const vmem_c = translateVmemHeaders(
        b,
        target,
        optimize,
        core_lib.getEmittedIncludeTree(),
        mem_lib.getEmittedIncludeTree(),
    );

    const mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });
    mod.addImport("vmem_c", vmem_c);
    mod.link_libc = true;
    mod.linkLibrary(mem_lib);
    mod.linkLibrary(core_zig_lib);

    const exe = b.addExecutable(.{ .name = "reader_vmem", .root_module = mod });
    b.installArtifact(exe);

    const test_step = b.step("test", "Run the reader_vmem workspace and CLI tests");

    const ws_mod = b.createModule(.{
        .root_source_file = b.path("src/workspace.zig"),
        .target = target,
        .optimize = optimize,
    });
    ws_mod.addImport("vmem_c", vmem_c);
    const ws_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/workspace_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    ws_test_mod.addImport("workspace", ws_mod);
    const ws_test = b.addTest(.{ .root_module = ws_test_mod });
    const run_ws = b.addRunArtifact(ws_test);
    ra8_build.configureHostTestRun(b, test_step, ws_test, run_ws);
    test_step.dependOn(&run_ws.step);

    const test_options = b.addOptions();
    test_options.addOptionPath("tool_exe", exe.getEmittedBin());
    const ztest_mod = b.createModule(.{
        .root_source_file = b.path("tests/reader_vmem_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    ztest_mod.addOptions("tool_options", test_options);
    const ztest = b.addTest(.{ .root_module = ztest_mod });
    const run_ztest = b.addRunArtifact(ztest);
    ra8_build.configureHostTestRun(b, test_step, ztest, run_ztest);
    test_step.dependOn(&run_ztest.step);
}
