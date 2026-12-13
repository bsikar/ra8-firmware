//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root build graph bridge for `dfu-tool` (RA8FW-1492).

const std = @import("std");

pub const step_description = "Verify native Zig DFU signing, encryption, and slot-staging tool";

pub fn add(
    b: *std.Build,
    dfu_step: *std.Build.Step,
    zig_test_step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) void {
    const lib_mod = b.createModule(.{
        .root_source_file = b.path("tools/ra8_dfu_tool/src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const exe = b.addExecutable(.{
        .name = "ra8_dfu_tool",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/ra8_dfu_tool/src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const run = b.addRunArtifact(exe);
    run.addArg("selftest");
    dfu_step.dependOn(&run.step);

    const test_mod = b.createModule(.{
        .root_source_file = b.path("tools/ra8_dfu_tool/tests/dfu_tool_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_mod.addImport("dfu_tool", lib_mod);
    const run_tests = b.addRunArtifact(b.addTest(.{ .root_module = test_mod }));
    dfu_step.dependOn(&run_tests.step);
    zig_test_step.dependOn(&run_tests.step);
}
