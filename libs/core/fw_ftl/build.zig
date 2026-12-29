//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_ftl`: pure-Zig Flash Translation Layer module (no static archive).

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

    const root_mod = b.addModule("fw_ftl", .{
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_if", .module = fw_if_mod },
        },
        .root_source_file = b.path("src/fw_ftl.zig"),
        .target = target,
        .optimize = optimize,
    });

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const mount_module = b.createModule(.{
        .root_source_file = b.path("src/internal/mount.zig"),
        .target = target,
        .optimize = optimize,
    });

    const test_step = b.step("test", "Run Zig fw_ftl tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = implementation_module })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mount_module })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = root_mod })).step);
}
