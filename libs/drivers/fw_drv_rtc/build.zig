//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone build definition for `fw_drv_rtc`: Zig RA8P1 RTC, VBATT
//! backup-domain, and calendar/timezone driver library.

const std = @import("std");

pub fn build(b: *std.Build) void {
    const fw_if_mod = b.dependency("if", .{}).module("fw_if");

    const mod = b.addModule("fw_drv_rtc", .{
        .root_source_file = b.path("src/root.zig"),
        .imports = &.{.{ .name = "fw_if", .module = fw_if_mod }},
    });

    if (b.dep_prefix.len != 0) return;

    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const test_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_if", .module = fw_if_mod }},
    });
    const unit_tests = b.addTest(.{
        .name = "fw_drv_rtc_tests",
        .root_module = test_mod,
    });
    const run_tests = b.addRunArtifact(unit_tests);
    const test_step = b.step("test", "Run host unit tests for fw_drv_rtc");
    test_step.dependOn(&run_tests.step);

    const m85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const freestanding_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = m85_target,
        .optimize = .ReleaseSmall,
        .imports = &.{.{ .name = "fw_if", .module = fw_if_mod }},
    });
    const freestanding_obj = b.addObject(.{
        .name = "fw_drv_rtc_m85_check",
        .root_module = freestanding_mod,
    });
    const freestanding_step = b.step(
        "freestanding-check",
        "Compile fw_drv_rtc for Cortex-M85 thumb-freestanding-eabihf",
    );
    freestanding_step.dependOn(&freestanding_obj.step);

    _ = mod;
}
