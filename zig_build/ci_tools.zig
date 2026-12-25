//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Wires `tools/ra8_ci_tools` unit tests and `--selftest` into `zig build test-zig`.

const std = @import("std");

pub fn addTests(
    b: *std.Build,
    zig_test_step: *std.Build.Step,
    optimize: std.builtin.OptimizeMode,
) void {
    const host_target = b.graph.host;
    const mod = b.createModule(.{
        .root_source_file = b.path("tools/ra8_ci_tools/src/root.zig"),
        .target = host_target,
        .optimize = optimize,
    });
    const test_mod = b.createModule(.{
        .root_source_file = b.path("tools/ra8_ci_tools/tests/ci_tools_test.zig"),
        .target = host_target,
        .optimize = optimize,
    });
    test_mod.addImport("ra8_ci_tools", mod);
    const tests = b.addTest(.{ .root_module = test_mod });
    zig_test_step.dependOn(&b.addRunArtifact(tests).step);

    const exe_mod = b.createModule(.{
        .root_source_file = b.path("tools/ra8_ci_tools/src/main.zig"),
        .target = host_target,
        .optimize = optimize,
    });
    exe_mod.addImport("ra8_ci_tools", mod);
    const exe = b.addExecutable(.{
        .name = "ra8_ci_tools",
        .root_module = exe_mod,
    });
    const run_selftest = b.addRunArtifact(exe);
    run_selftest.addArg("--selftest");
    run_selftest.setCwd(b.path("."));
    run_selftest.expectExitCode(0);
    zig_test_step.dependOn(&run_selftest.step);
}
