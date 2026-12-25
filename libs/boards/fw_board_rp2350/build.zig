//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig build graph for `libs/boards/fw_board_rp2350` (Raspberry Pi RP2350 /
//! Armv8-M Cortex-M33 board package + bootable freestanding ELF demo).

const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const if_dep = b.dependency("if", .{
        .target = target,
        .optimize = optimize,
    });
    const fw_if_api_mod = if_dep.module("fw_if_api");
    const fw_if_mod = if_dep.module("fw_if");

    const board_mod = b.addModule("fw_board_rp2350", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "fw_if_api", .module = fw_if_api_mod },
            .{ .name = "fw_if", .module = fw_if_mod },
        },
    });

    // Host unit tests (`zig build test`).
    const test_step = b.step("test", "Run host unit tests for RP2350 startup, MPU, scheduler, and HAL adapters");
    const unit_tests = b.addTest(.{ .root_module = board_mod });
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);

    // Bootable Cortex-M33 freestanding ELF (`zig build demo`).
    const m33_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m33 },
        .cpu_features_add = std.Target.arm.featureSet(&.{.fp_armv8d16sp}),
    });

    const if_m33_dep = b.dependency("if", .{
        .target = m33_target,
        .optimize = .ReleaseSmall,
    });
    const board_m33_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = m33_target,
        .optimize = .ReleaseSmall,
        .imports = &.{
            .{ .name = "fw_if_api", .module = if_m33_dep.module("fw_if_api") },
            .{ .name = "fw_if", .module = if_m33_dep.module("fw_if") },
        },
    });
    const demo_mod = b.createModule(.{
        .root_source_file = b.path("src/demo_main.zig"),
        .target = m33_target,
        .optimize = .ReleaseSmall,
        .imports = &.{
            .{ .name = "fw_board_rp2350", .module = board_m33_mod },
            .{ .name = "fw_if_api", .module = if_m33_dep.module("fw_if_api") },
            .{ .name = "fw_if", .module = if_m33_dep.module("fw_if") },
        },
    });

    const demo_elf = b.addExecutable(.{
        .name = "rp2350_demo.elf",
        .root_module = demo_mod,
    });
    demo_elf.setLinkerScript(b.path("ld/rp2350.ld"));
    demo_elf.entry = .{ .symbol_name = "Reset_Handler" };
    demo_elf.link_gc_sections = true;
    demo_elf.link_function_sections = true;
    demo_elf.link_data_sections = true;

    const install_demo = b.addInstallArtifact(demo_elf, .{});
    b.getInstallStep().dependOn(&install_demo.step);

    const demo_step = b.step("demo", "Cross-compile bootable RP2350 Cortex-M33 freestanding ELF");
    demo_step.dependOn(&install_demo.step);
}
