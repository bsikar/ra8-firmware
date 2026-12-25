//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_app_sdk`: freestanding Zig `.fwapp` SDK and four
//! sample apps (Calculator, 2048, Pomodoro, Hex Viewer).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const fw_app_dep = b.dependency("fw_app", .{ .target = target, .optimize = optimize });
    const app_runtime_mod = fw_app_dep.module("app_runtime");

    const sdk_mod = b.addModule("fw_app_sdk", .{
        .root_source_file = b.path("src/root.zig"),
        .imports = &.{.{ .name = "app_runtime", .module = app_runtime_mod }},
    });

    // Host unit & sample-app end-to-end tests (`zig build test`).
    const test_step = b.step("test", "Run freestanding fw_app_sdk and sample app tests");
    const sdk_inline_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "app_runtime", .module = app_runtime_mod }},
    });
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = sdk_inline_mod })).step);
    inline for (.{ "tests/sdk_test.zig", "tests/samples_test.zig" }) |path| {
        const tm = b.createModule(.{
            .root_source_file = b.path(path),
            .target = target,
            .optimize = optimize,
        });
        tm.addImport("fw_app_sdk", sdk_mod);
        tm.addImport("app_runtime", app_runtime_mod);
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = tm })).step);
    }

    // Freestanding Cortex-M85 compile verification (`zig build arm-check`).
    const arm_check_step = b.step(
        "arm-check",
        "Cross-compile fw_app_sdk and all 4 sample apps for freestanding Cortex-M85",
    );
    const m85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
        .cpu_features_add = std.Target.arm.featureSet(&.{.fp_armv8d16sp}),
    });
    const fw_app_arm = b.dependency("fw_app", .{ .target = m85_target, .optimize = .ReleaseSmall });
    const arm_runtime_mod = fw_app_arm.module("app_runtime");
    const arm_sdk_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = m85_target,
        .optimize = .ReleaseSmall,
        .imports = &.{.{ .name = "app_runtime", .module = arm_runtime_mod }},
    });
    const arm_anchor_mod = b.createModule(.{
        .root_source_file = b.path("src/arm_entry.zig"),
        .target = m85_target,
        .optimize = .ReleaseSmall,
        .imports = &.{.{ .name = "fw_app_sdk", .module = arm_sdk_mod }},
    });
    const obj = b.addObject(.{
        .name = "fw_app_sdk_m85",
        .root_module = arm_anchor_mod,
    });
    const install_obj = b.addInstallFile(obj.getEmittedBin(), "arm-check/fw_app_sdk_m85.o");
    arm_check_step.dependOn(&install_obj.step);
}
