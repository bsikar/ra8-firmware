//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for pure-Zig `fw_wifi` (no static archive).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const c6_mod = b.dependency("fw_c6link", .{ .target = target, .optimize = optimize }).module("fw_c6link");

    const wifi_mod = b.addModule("fw_wifi", .{
        .root_source_file = b.path("src/fw_wifi.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "fw_core", .module = core_mod },
            .{ .name = "fw_c6link", .module = c6_mod },
        },
    });

    const implementation_module = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_module = b.createModule(.{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = b.path("src/wifi.zig"),
        .target = target,
        .optimize = optimize,
    });

    const abi_test_module = b.createModule(.{
        .root_source_file = b.path("tests/abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_module.addImport("abi", abi_module);

    const wifi_log_fixture_obj = b.addObject(.{
        .name = "fw_wifi_inline_log_fixture",
        .root_module = b.createModule(.{
            .root_source_file = b.path("tests/log_fixture.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const wifi_inline_mod = b.createModule(.{
        .imports = &.{.{ .name = "fw_core", .module = core_mod }},
        .root_source_file = b.path("src/wifi.zig"),
        .target = target,
        .optimize = optimize,
    });
    wifi_inline_mod.addObject(wifi_log_fixture_obj);

    const wifi_types_mod = b.createModule(.{
        .root_source_file = b.path("src/fw_wifi_types.zig"),
        .target = target,
        .optimize = optimize,
    });

    const test_step = b.step("test", "Run Zig fw_wifi tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = implementation_module })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = abi_test_module })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = wifi_types_mod })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = wifi_mod })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = wifi_inline_mod })).step);
}
