//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_lsm6dso`: the LSM6DSO bit-field encoders, exported ABI
//! membrane, and I2C binder.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const fw_if_mod = b.dependency("if", .{
        .target = target,
        .optimize = optimize,
    }).module("fw_if");

    _ = b.addModule("fw_lsm6dso", .{
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_if", .module = fw_if_mod },
        },
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = b.path("src/fw_lsm6dso.zig"),
        .target = target,
        .optimize = optimize,
    });
    const bind_module = b.createModule(.{
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_if", .module = fw_if_mod },
        },
        .root_source_file = b.path("src/bind.zig"),
        .target = target,
        .optimize = optimize,
    });

    const test_step = b.step("test", "Run Zig fw_lsm6dso tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = implementation_module })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = abi_module })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = bind_module })).step);
}
