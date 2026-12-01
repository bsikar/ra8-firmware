//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_target_model`. The library is a pure-Zig module with
//! no C ABI and no archive to install; consumers import the `ra8_target_model`
//! module directly.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const module = b.addModule("ra8_target_model", .{
        .root_source_file = b.path("src/root.zig"),
    });

    const test_step = b.step("test", "Run Zig ra8_target_model tests");

    const test_module = b.createModule(.{
        .root_source_file = b.path("tests/target_model_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_module.addImport("ra8_target_model", module);
    const tests = b.addTest(.{ .root_module = test_module });
    test_step.dependOn(&b.addRunArtifact(tests).step);
}
