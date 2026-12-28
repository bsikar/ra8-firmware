//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_box`: pure-Zig box layout module and tests.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const core_mod = b.addModule("core", .{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const box_mod = b.addModule("fw_box", .{
        .root_source_file = b.path("src/fw_box.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "core", .module = core_mod }},
    });

    const internal_tests = b.addTest(.{ .root_module = core_mod });
    const root_tests = b.addTest(.{ .root_module = box_mod });
    const api_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/abi.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_box", .module = box_mod }},
    });
    const api_tests = b.addTest(.{ .root_module = api_test_mod });

    const test_step = b.step("test", "Run Zig fw_box tests");
    test_step.dependOn(&b.addRunArtifact(internal_tests).step);
    test_step.dependOn(&b.addRunArtifact(root_tests).step);
    test_step.dependOn(&b.addRunArtifact(api_tests).step);
}
