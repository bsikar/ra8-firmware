//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_camera`: pure-Zig camera facade and backends (no static archive).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const jpeg_mod = b.dependency("fw_jpeg", .{ .target = target, .optimize = optimize }).module("fw_jpeg");
    const ov5640_mod = b.dependency("fw_ov5640", .{ .target = target, .optimize = optimize }).module("fw_ov5640");

    const camera_abi_types_mod = b.addModule("camera_abi_types", .{
        .root_source_file = b.path("src/abi_types.zig"),
    });
    const cam_mod = b.addModule("fw_camera", .{
        .root_source_file = b.path("src/fw_camera.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_jpeg", .module = jpeg_mod },
            .{ .name = "fw_ov5640", .module = ov5640_mod },
            .{ .name = "camera_abi_types", .module = camera_abi_types_mod },
        },
    });

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const facade_module = b.createModule(.{
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "camera_abi_types", .module = camera_abi_types_mod },
        },
        .root_source_file = b.path("src/camera.zig"),
        .target = target,
        .optimize = optimize,
    });
    const test_jpeg_mod = b.createModule(.{
        .root_source_file = b.path("tests/test_fw_jpeg.zig"),
        .target = target,
        .optimize = optimize,
    });
    const backends_module = b.createModule(.{
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_jpeg", .module = test_jpeg_mod },
            .{ .name = "fw_ov5640", .module = ov5640_mod },
            .{ .name = "camera_abi_types", .module = camera_abi_types_mod },
        },
        .root_source_file = b.path("src/backends.zig"),
        .target = target,
        .optimize = optimize,
    });

    const internal_tests = b.addTest(.{ .root_module = implementation_module });

    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("facade", facade_module);
    const abi_tests = b.addTest(.{ .root_module = abi_test_module });

    const backends_test_module = b.createModule(.{
        .root_source_file = b.path("tests/backends.zig"),
        .target = target,
        .optimize = optimize,
    });
    backends_test_module.addImport("camera", backends_module);
    backends_test_module.addImport("test_fw_jpeg", test_jpeg_mod);
    const backends_tests = b.addTest(.{ .root_module = backends_test_module });

    const test_step = b.step("test", "Run Zig fw_camera tests");
    test_step.dependOn(&b.addRunArtifact(internal_tests).step);
    test_step.dependOn(&b.addRunArtifact(abi_tests).step);
    test_step.dependOn(&b.addRunArtifact(backends_tests).step);

    const abi_types_mod = b.createModule(.{
        .root_source_file = b.path("src/abi_types.zig"),
        .target = target,
        .optimize = optimize,
    });
    const source_memory_mod = b.createModule(.{
        .imports = &.{.{ .name = "camera_abi_types", .module = camera_abi_types_mod }},
        .root_source_file = b.path("src/source_memory.zig"),
        .target = target,
        .optimize = optimize,
    });
    const codec_passthrough_mod = b.createModule(.{
        .imports = &.{.{ .name = "camera_abi_types", .module = camera_abi_types_mod }},
        .root_source_file = b.path("src/codec_passthrough.zig"),
        .target = target,
        .optimize = optimize,
    });
    for ([_]*std.Build.Module{ cam_mod, abi_types_mod, facade_module, source_memory_mod, codec_passthrough_mod }) |m| {
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = m })).step);
    }
}
