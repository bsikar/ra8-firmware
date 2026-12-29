//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding SRAM build for the confirming DFU sample payload.

const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = .{
            .cpu_arch = .thumb,
            .os_tag = .freestanding,
            .abi = .eabihf,
            .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
        },
    });
    const optimize = b.standardOptimizeOption(.{
        .preferred_optimize_mode = .ReleaseSmall,
    });

    const dfu_dep = b.dependency("ra8_dfu", .{ .target = target, .optimize = optimize });
    const hal_dep = b.dependency("ra8_hal", .{ .target = target, .optimize = optimize });

    const root_module = b.createModule(.{
        .root_source_file = b.path("confirm_payload.zig"),
        .target = target,
        .optimize = optimize,
        .unwind_tables = .none,
        .imports = &.{
            .{ .name = "ra8_dfu", .module = dfu_dep.module("ra8_dfu") },
            .{ .name = "ra8_hal", .module = hal_dep.module("ra8_hal") },
        },
    });

    const exe = b.addExecutable(.{
        .name = "confirm_payload",
        .root_module = root_module,
    });
    exe.setLinkerScript(b.path("confirm_payload.ld"));
    exe.entry = .{ .symbol_name = "payload_reset" };
    exe.bundle_compiler_rt = true;
    exe.link_function_sections = true;
    exe.link_data_sections = true;
    exe.link_gc_sections = true;
    b.installArtifact(exe);
}
