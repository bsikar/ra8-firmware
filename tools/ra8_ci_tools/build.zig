//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_ci_tools`, the native Zig CLI replacing
//! `ci/validate_ci_config.py`, `scripts/ci/*.py`, and the remaining
//! `scripts/secrets/*` helpers under RA8FW-1585.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    const optimize = b.standardOptimizeOption(.{});

    const root_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const exe_module = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });
    exe_module.addImport("ra8_ci_tools", root_module);

    const exe = b.addExecutable(.{
        .name = "ra8_ci_tools",
        .root_module = exe_module,
    });
    b.installArtifact(exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();
    b.step("run", "Run the ra8_ci_tools CLI").dependOn(&run_cmd.step);

    const test_module = b.createModule(.{
        .root_source_file = b.path("tests/ci_tools_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_module.addImport("ra8_ci_tools", root_module);
    const unit_tests = b.addTest(.{ .root_module = test_module });

    const test_step = b.step("test", "Run ra8_ci_tools unit tests");
    const run_tests = b.addRunArtifact(unit_tests);
    ra8_build.configureHostTestRun(b, test_step, unit_tests, run_tests);
    test_step.dependOn(&run_tests.step);
}
