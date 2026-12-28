//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host CLI and library replacing Python/shell helpers in scripts/emu and scripts/hil.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    const optimize = b.standardOptimizeOption(.{});

    const lib_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const main_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });
    main_mod.addImport("ra8_emu_hil", lib_mod);

    const exe = b.addExecutable(.{
        .name = "ra8_emu_hil",
        .root_module = main_mod,
    });
    b.installArtifact(exe);

    const run_tool = b.addRunArtifact(exe);
    run_tool.step.dependOn(b.getInstallStep());
    run_tool.addPassthruArgs();
    const run_step = b.step("run", "Run ra8_emu_hil");
    run_step.dependOn(&run_tool.step);

    const test_options = b.addOptions();
    test_options.addOptionPath("tool_exe", exe.getEmittedBin());

    const test_mod = b.createModule(.{
        .root_source_file = b.path("tests/emu_hil.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_mod.addImport("ra8_emu_hil", lib_mod);
    test_mod.addOptions("tool_options", test_options);

    const tests = b.addTest(.{ .root_module = test_mod });
    const test_step = b.step("test", "Run ra8_emu_hil tests");
    const run_tests = b.addRunArtifact(tests);
    ra8_build.configureHostTestRun(b, test_step, tests, run_tests);
    test_step.dependOn(&run_tests.step);
    for ([_][]const u8{ "src/fs_util.zig", "src/emu_resolve.zig", "src/hil_probes.zig" }) |src_root| {
        const m = b.createModule(.{
            .root_source_file = b.path(src_root),
            .target = target,
            .optimize = optimize,
        });
        const t = b.addTest(.{ .root_module = m });
        const run_unit = b.addRunArtifact(t);
        ra8_build.configureHostTestRun(b, test_step, t, run_unit);
        test_step.dependOn(&run_unit.step);
    }
}
