//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `soc_ra8`: canonical pure-Zig register definitions and
//! inline MMIO helpers for all RA8 SoC peripherals. Zero C or libc dependencies.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const soc_mod = b.addModule("soc_ra8", .{
        .root_source_file = b.path("src/root.zig"),
    });

    // Freestanding Cortex-M85 verification: ensures zero @cImport / libc deps.
    const arm_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
        .os_tag = .freestanding,
        .abi = .eabihf,
    });
    const arm_mod = b.createModule(.{
        .root_source_file = b.path("tests/freestanding_check.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
    });
    arm_mod.addImport("soc_ra8", soc_mod);
    const arm_lib = b.addLibrary(.{
        .name = "soc_ra8_freestanding_check",
        .linkage = .static,
        .root_module = arm_mod,
    });
    arm_lib.bundle_compiler_rt = false;
    const freestanding_step = b.step(
        "freestanding-check",
        "Verify pure-Zig thumb-freestanding-eabihf Cortex-M85 compilation",
    );
    freestanding_step.dependOn(&arm_lib.step);

    // Pure-Zig host tests (unit tests + ABI/layout/MMIO contract tests).
    const test_step = b.step("test", "Run pure-Zig soc_ra8 unit and contract tests");

    const unit_mod = b.createModule(.{
        .root_source_file = b.path("tests/soc_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    unit_mod.addImport("soc_ra8", soc_mod);
    const unit_tests = b.addTest(.{ .root_module = unit_mod });
    test_step.dependOn(&b.addRunArtifact(unit_tests).step);

    const parity_mod = b.createModule(.{
        .root_source_file = b.path("tests/parity_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    parity_mod.addImport("soc_ra8", soc_mod);
    const parity_tests = b.addTest(.{ .root_module = parity_mod });
    test_step.dependOn(&b.addRunArtifact(parity_tests).step);
}
