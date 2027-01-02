//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone build graph for `fw_drv_camera`. Exports a target-agnostic Zig
//! module with an early `b.dep_prefix.len != 0` consumer guard so external
//! consumers import it cleanly via ZON.

const std = @import("std");

pub fn build(b: *std.Build) void {
    const fw_if_mod = b.dependency("if", .{}).module("fw_if");

    _ = b.addModule("fw_drv_camera", .{
        .root_source_file = b.path("src/root.zig"),
        .imports = &.{.{ .name = "fw_if", .module = fw_if_mod }},
    });
    if (b.dep_prefix.len != 0) return;

    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const test_step = b.step("test", "Run Zig fw_drv_camera unit tests");
    const roots = [_][]const u8{
        "src/root.zig",
        "src/bus.zig",
        "src/imx708.zig",
        "src/dw9807.zig",
        "src/af_controller.zig",
        "src/isp.zig",
        "src/exposure.zig",
        "src/jpeg_encoder.zig",
        "src/exif.zig",
        "src/burst_pipeline.zig",
        "src/burst_timelapse.zig",
        "src/ae_awb_guard.zig",
        "src/jpeg_budget.zig",
        "src/fault_recovery.zig",
    };
    for (roots) |root| {
        const mod = b.createModule(.{
            .root_source_file = b.path(root),
            .target = target,
            .optimize = optimize,
            .imports = &.{.{ .name = "fw_if", .module = fw_if_mod }},
        });
        test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mod })).step);
    }

    const arm_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const arm_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
        .imports = &.{.{ .name = "fw_if", .module = fw_if_mod }},
    });
    const arm_obj = b.addObject(.{
        .name = "fw_drv_camera_m85_check",
        .root_module = arm_mod,
    });
    const fs_step = b.step("freestanding-check", "Verify Cortex-M85 freestanding compilation");
    fs_step.dependOn(&arm_obj.step);
}
