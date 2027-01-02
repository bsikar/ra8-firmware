//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_wdt_supervisor`: Zig watchdog supervisor module
//! and tests.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const sup_mod = b.addModule("fw_wdt_supervisor", .{
        .root_source_file = b.path("src/fw_wdt_supervisor.zig"),
        .target = target,
        .optimize = optimize,
    });

    const core_mod = b.createModule(.{
        .root_source_file = b.path("src/internal/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const test_step = b.step("test", "Run Zig fw_wdt_supervisor tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = core_mod })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = sup_mod })).step);

    const cm85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const cm85_mod = b.createModule(.{
        .root_source_file = b.path("src/fw_wdt_supervisor.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    const check_freestanding = b.step("check-freestanding", "Verify freestanding Cortex-M85 compilation");
    check_freestanding.dependOn(&b.addObject(.{
        .name = "fw_wdt_supervisor_cm85_check",
        .root_module = cm85_mod,
    }).step);
}
