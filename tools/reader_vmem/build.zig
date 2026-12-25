//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! tools/reader_vmem -- pure Zig host build of the page-cache trace driver.
//! Drives the real `fw_vmem`/`ra8_vsource` archive over a synthetic book read
//! and publishes an atomic trace for `cache_bench`.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    const optimize = b.standardOptimizeOption(.{ .preferred_optimize_mode = .ReleaseFast });

    const core_dep = b.dependency("fw_core", .{ .target = target, .optimize = optimize });
    const core_zig_lib = core_dep.artifact("fw_core_zig");
    const mem_dep = b.dependency("fw_mem", .{ .target = target, .optimize = optimize });
    const mem_lib = mem_dep.artifact("fw_mem");

    const mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });
    mod.addImport("fw_core", core_dep.module("fw_core"));
    mod.addImport("fw_mem", mem_dep.module("fw_mem"));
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
    ws_mod.addImport("fw_mem", mem_dep.module("fw_mem"));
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
    const ws_inline_test = b.addTest(.{ .root_module = ws_mod });
    const run_ws_inline = b.addRunArtifact(ws_inline_test);
    ra8_build.configureHostTestRun(b, test_step, ws_inline_test, run_ws_inline);
    test_step.dependOn(&run_ws_inline.step);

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
