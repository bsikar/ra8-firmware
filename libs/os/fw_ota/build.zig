//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_ota`: pure-Zig OTA orchestration, manifest parser,
//! and shared `fw_update` pipeline integration.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");

    const update_dep = b.dependency("fw_update", .{
        .target = target,
        .optimize = optimize,
    });
    const update_err = update_dep.module("err");
    const update_pipeline = update_dep.module("pipeline");
    const update_session = update_dep.module("session");
    const update_bundle = update_dep.module("bundle");

    const fw_ota_mod = b.addModule("fw_ota", .{
        .root_source_file = b.path("src/fw_ota.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "err", .module = update_err },
            .{ .name = "pipeline", .module = update_pipeline },
            .{ .name = "session", .module = update_session },
            .{ .name = "bundle", .module = update_bundle },
        },
    });

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const parse_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = b.path("src/ota_parse.zig"),
        .target = target,
        .optimize = optimize,
    });

    const internal_test_module = b.createModule(.{
        .root_source_file = b.path("tests/internal.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "implementation", .module = implementation_module }},
    });

    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "abi", .module = parse_module }},
    });

    const orchestration_test_module = b.createModule(.{
        .root_source_file = b.path("tests/orchestration.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "abi", .module = fw_ota_mod },
            .{ .name = "pipeline", .module = update_pipeline },
            .{ .name = "bundle", .module = update_bundle },
        },
    });

    const test_step = b.step("test", "Run Zig fw_ota tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = internal_test_module })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = abi_test_module })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = orchestration_test_module })).step);

    if (target.result.os.tag != .freestanding) {
        const bundle_test_mod = b.createModule(.{
            .root_source_file = b.path("tests/ota_bundle_abi.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .imports = &.{
                .{ .name = "fw_core", .module = core_mod },
                .{ .name = "fw_ota", .module = fw_ota_mod },
                .{ .name = "fw_bundle", .module = update_bundle },
            },
        });
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = bundle_test_mod })).step);
    }
}
