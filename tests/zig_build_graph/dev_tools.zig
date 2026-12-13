//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Wires `tools/ra8_dev` unit tests and `--selftest` smoke checks into the
//! root Zig build graph's `test-zig` step (RA8FW-1580).

const std = @import("std");

pub fn addTests(
    b: *std.Build,
    zig_test_step: *std.Build.Step,
    optimize: std.builtin.OptimizeMode,
) void {
    const host_target = b.graph.host;
    const dev_module = b.createModule(.{
        .root_source_file = b.path("tools/ra8_dev/src/root.zig"),
        .target = host_target,
        .optimize = optimize,
    });
    const test_module = b.createModule(.{
        .root_source_file = b.path("tools/ra8_dev/tests/dev_tools_test.zig"),
        .target = host_target,
        .optimize = optimize,
    });
    test_module.addImport("ra8_dev", dev_module);
    const dev_tests = b.addTest(.{ .root_module = test_module });
    const run_dev_tests = b.addRunArtifact(dev_tests);
    zig_test_step.dependOn(&run_dev_tests.step);

    const exe_module = b.createModule(.{
        .root_source_file = b.path("tools/ra8_dev/src/main.zig"),
        .target = host_target,
        .optimize = optimize,
    });
    exe_module.addImport("ra8_dev", dev_module);
    const dev_exe = b.addExecutable(.{
        .name = "ra8_dev",
        .root_module = exe_module,
    });
    const run_selftest = b.addRunArtifact(dev_exe);
    run_selftest.addArg("--selftest");
    run_selftest.setCwd(b.path("."));
    run_selftest.expectExitCode(0);
    zig_test_step.dependOn(&run_selftest.step);
}
