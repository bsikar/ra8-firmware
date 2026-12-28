//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_camera_io`: pure-Zig camera streaming bridge (no static archive).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const cam_mod = b.dependency("fw_camera", .{ .target = target, .optimize = optimize }).module("fw_camera");
    const fw_if_mod = b.dependency("if", .{
        .target = target,
        .optimize = optimize,
    }).module("fw_if");

    const root_mod = b.addModule("fw_camera_io", .{
        .imports = &.{
            .{ .name = "fw_camera", .module = cam_mod },
            .{ .name = "fw_if", .module = fw_if_mod },
        },
        .root_source_file = b.path("src/fw_camera_io.zig"),
        .target = target,
        .optimize = optimize,
    });

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const internal_tests = b.addTest(.{ .root_module = implementation_module });

    const bridge_module = b.createModule(.{
        .imports = &.{
            .{ .name = "fw_camera", .module = cam_mod },
            .{ .name = "fw_if", .module = fw_if_mod },
        },
        .root_source_file = b.path("src/fw_camera_stream.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("bridge", bridge_module);
    abi_test_module.addImport("fw_camera", cam_mod);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const test_step = b.step("test", "Run Zig fw_camera_io tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = root_mod })).step);
    test_step.dependOn(&b.addRunArtifact(internal_tests).step);
    test_step.dependOn(&b.addRunArtifact(abi_tests).step);
}
