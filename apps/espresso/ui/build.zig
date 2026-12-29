//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `espresso_ui`: pure-Zig freestanding RA8D2 Cortex-M85
//! 1024x600 GLCDC espresso dashboard (RA8FW-2085).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const ui_mod = b.addModule("espresso_ui", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const unit_tests = b.addTest(.{ .root_module = ui_mod });
    const test_step = b.step("test", "Run host unit tests for espresso_ui");
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);

    const cm85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const cm85_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    const cm85_obj = b.addObject(.{
        .name = "espresso_ui_cm85_check",
        .root_module = cm85_mod,
    });
    const check_step = b.step(
        "check-freestanding",
        "Verify freestanding Cortex-M85 compilation of espresso_ui",
    );
    check_step.dependOn(&cm85_obj.step);
}
