//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `espresso_fw_m33`: zero-heap deterministic RA8D2 Cortex-M33
//! espresso control and safety core (RA8FW-2083).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const wdt_dep = b.dependency("fw_wdt_supervisor", .{
        .target = target,
        .optimize = optimize,
    });

    const m33_mod = b.addModule("espresso_fw_m33", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    m33_mod.addImport("fw_wdt_supervisor", wdt_dep.module("fw_wdt_supervisor"));

    const test_step = b.step("test", "Run host unit tests for espresso_fw_m33");
    const root_tests = b.addTest(.{ .root_module = m33_mod });
    test_step.dependOn(&b.addRunArtifact(root_tests).step);

    const m33_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m33 },
    });
    const wdt_m33_dep = b.dependency("fw_wdt_supervisor", .{
        .target = m33_target,
        .optimize = .ReleaseSmall,
    });
    const m33_free_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = m33_target,
        .optimize = .ReleaseSmall,
    });
    m33_free_mod.addImport("fw_wdt_supervisor", wdt_m33_dep.module("fw_wdt_supervisor"));
    const free_obj = b.addObject(.{
        .name = "espresso_fw_m33_freestanding",
        .root_module = m33_free_mod,
    });
    const free_step = b.step(
        "freestanding-check",
        "Verify thumb-freestanding Cortex-M33 compilation",
    );
    free_step.dependOn(&free_obj.step);
}
