//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! mkfontimg -- pure-Zig FAT16 SD-card image builder for font files.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    const optimize = b.standardOptimizeOption(.{});

    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const fs_dep = b.dependency("fw_fs", .{ .target = target, .optimize = optimize });
    const fs_mod = fs_dep.module("fw_fs");
    const fs_lib = fs_dep.artifact("fw_fs");

    const mod = b.createModule(.{
        .root_source_file = b.path("src/mkfontimg.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    mod.addImport("fw_core", core_mod);
    mod.addImport("fw_fs", fs_mod);
    mod.linkLibrary(fs_lib);

    const exe = b.addExecutable(.{ .name = "mkfontimg", .root_module = mod });
    b.installArtifact(exe);

    const integration = b.addSystemCommand(&.{ "bash", "tests/integration.sh" });
    integration.setCwd(b.path("."));
    integration.addArtifactArg(exe);
    integration.expectExitCode(0);
    const test_step = b.step("test", "Run the mkfontimg integration suite");
    test_step.dependOn(&integration.step);

    const test_options = b.addOptions();
    test_options.addOptionPath("tool_exe", exe.getEmittedBin());
    const ztest_mod = b.createModule(.{
        .root_source_file = b.path("tests/mkfontimg_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    ztest_mod.addOptions("tool_options", test_options);
    const ztest = b.addTest(.{ .root_module = ztest_mod });
    const run_ztest = b.addRunArtifact(ztest);
    ra8_build.configureHostTestRun(b, test_step, ztest, run_ztest);
    test_step.dependOn(&run_ztest.step);
    const mkfontimg_inline_test = b.addTest(.{ .root_module = mod });
    const run_mkfontimg_inline = b.addRunArtifact(mkfontimg_inline_test);
    ra8_build.configureHostTestRun(b, test_step, mkfontimg_inline_test, run_mkfontimg_inline);
    test_step.dependOn(&run_mkfontimg_inline.step);
}
