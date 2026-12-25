//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! exfat_mkimage -- build an exFAT volume image through the real fw_fs.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    const optimize = b.standardOptimizeOption(.{});

    const core_dep = b.dependency("fw_core", .{ .target = target, .optimize = optimize });
    const fs_dep = b.dependency("fw_fs", .{ .target = target, .optimize = optimize });
    const fs_lib = fs_dep.artifact("fw_fs");

    const mod = b.createModule(.{
        .root_source_file = b.path("src/exfat_mkimage.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("fw_core", core_dep.module("fw_core"));
    mod.addImport("fw_fs", fs_dep.module("fw_fs"));
    mod.linkLibrary(fs_lib);

    const exe = b.addExecutable(.{ .name = "exfat_mkimage", .root_module = mod });
    b.installArtifact(exe);

    const integration = b.addSystemCommand(&.{ "bash", "tests/integration.sh" });
    integration.setCwd(b.path("."));
    integration.addArtifactArg(exe);
    integration.expectExitCode(0);
    const test_step = b.step("test", "Run the exfat_mkimage integration suite");
    test_step.dependOn(&integration.step);

    const test_options = b.addOptions();
    test_options.addOptionPath("tool_exe", exe.getEmittedBin());
    const ztest_mod = b.createModule(.{
        .root_source_file = b.path("tests/exfat_mkimage_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    ztest_mod.addOptions("tool_options", test_options);
    const ztest = b.addTest(.{ .root_module = ztest_mod });
    const run_ztest = b.addRunArtifact(ztest);
    ra8_build.configureHostTestRun(b, test_step, ztest, run_ztest);
    test_step.dependOn(&run_ztest.step);
    const inline_tests = b.addTest(.{ .root_module = mod });
    const run_inline = b.addRunArtifact(inline_tests);
    ra8_build.configureHostTestRun(b, test_step, inline_tests, run_inline);
    test_step.dependOn(&run_inline.step);
}
