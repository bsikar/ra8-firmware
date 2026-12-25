//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! mkbookimg -- pure-Zig FAT32 SD-card image builder for .rabook files.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    const optimize = b.standardOptimizeOption(.{ .preferred_optimize_mode = .ReleaseFast });

    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const imgdec_mod = b.dependency("fw_imgdec", .{ .target = target, .optimize = optimize }).module("fw_imgdec");
    const mem_lib = b.dependency("fw_mem", .{ .target = target, .optimize = optimize }).artifact("fw_mem");
    const fs_dep = b.dependency("fw_fs", .{ .target = target, .optimize = optimize });
    const fs_mod = fs_dep.module("fw_fs");
    const fs_lib = fs_dep.artifact("fw_fs");

    const mod = b.createModule(.{
        .root_source_file = b.path("src/mkbookimg.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    mod.addImport("fw_core", core_mod);
    mod.addImport("fw_imgdec", imgdec_mod);
    mod.addImport("fw_fs", fs_mod);
    mod.linkLibrary(mem_lib);
    mod.linkLibrary(fs_lib);

    const exe = b.addExecutable(.{ .name = "mkbookimg", .root_module = mod });
    b.installArtifact(exe);

    const integration_step = b.step("integration", "Run the mkbookimg integration suite");
    const cmd = b.addSystemCommand(&.{ "bash", "tests/integration.sh" });
    cmd.setCwd(b.path("."));
    cmd.addArtifactArg(exe);
    integration_step.dependOn(&cmd.step);

    const test_step = b.step("test", "Run the mkbookimg contract tests");
    const test_options = b.addOptions();
    test_options.addOptionPath("tool_exe", exe.getEmittedBin());
    const ztest_mod = b.createModule(.{
        .root_source_file = b.path("tests/mkbookimg_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    ztest_mod.addOptions("tool_options", test_options);
    const ztest = b.addTest(.{ .root_module = ztest_mod });
    const run_ztest = b.addRunArtifact(ztest);
    ra8_build.configureHostTestRun(b, test_step, ztest, run_ztest);
    test_step.dependOn(&run_ztest.step);
    const mkbookimg_inline_test = b.addTest(.{ .root_module = mod });
    const run_mkbookimg_inline = b.addRunArtifact(mkbookimg_inline_test);
    ra8_build.configureHostTestRun(b, test_step, mkbookimg_inline_test, run_mkbookimg_inline);
    test_step.dependOn(&run_mkbookimg_inline.step);
}
