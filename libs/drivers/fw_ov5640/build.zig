//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_ov5640`: installs the static ABI archive and covers
//! the register scene tables, decode arithmetic, exported API, and I2C binder.
//!
//! No build options: the SCCB transport and the delay callback are
//! caller-supplied seams on both the host and the target, so nothing about
//! this library is configured at compile time.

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
    const root_mod = b.addModule("fw_ov5640", .{
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_if", .module = fw_if_mod },
        },
        .root_source_file = b.path("src/fw_ov5640.zig"),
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
        .root_source_file = b.path("src/ov5640.zig"),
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
    const i2c_bind_test_mod = b.createModule(.{
        .root_source_file = b.path("src/internal/i2c_bind.zig"),
        .target = target,
        .optimize = optimize,
    });

    const test_step = b.step("test", "Run Zig fw_ov5640 tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = implementation_module })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = abi_module })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = bind_module })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = i2c_bind_test_mod })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = root_mod })).step);
}
