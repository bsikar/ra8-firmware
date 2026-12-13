//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root graph bridge for native Zig build-path, file-size, SG-offset,
//! freestanding-runtime, and tool-version checks (RA8FW-1497).

const std = @import("std");

pub const step_description = "Run native Zig build checks (file sizes, freestanding runtime, CMake paths, tool versions)";

pub fn add(
    b: *std.Build,
    checks_step: *std.Build.Step,
    zig_test_step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
) void {
    const lib_mod = b.createModule(.{
        .root_source_file = b.path("tools/ra8_build_checks/src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const exe = b.addExecutable(.{
        .name = "ra8_build_checks",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tools/ra8_build_checks/src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const run = b.addRunArtifact(exe);
    run.addArg("all");
    checks_step.dependOn(&run.step);

    const test_mod = b.createModule(.{
        .root_source_file = b.path("tools/ra8_build_checks/tests/checks_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_mod.addImport("checks_lib", lib_mod);
    zig_test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = test_mod })).step);
}
