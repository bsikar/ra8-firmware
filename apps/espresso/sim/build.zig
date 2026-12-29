//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone build graph for the pure-Zig Gaggia Classic E24 (SIN035R)
//! thermal/hydraulic plant model and closed-loop profile sweeps (RA8FW-2082).

const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const plant_mod = b.addModule("espresso_plant_core", .{
        .root_source_file = b.path("src/espresso_plant_core.zig"),
        .target = target,
        .optimize = optimize,
    });

    const unit_tests = b.addTest(.{
        .root_module = plant_mod,
    });
    const run_tests = b.addRunArtifact(unit_tests);

    const test_step = b.step("test", "Run espresso_plant_core physics and profile sweep tests");
    test_step.dependOn(&run_tests.step);

    const cli_mod = b.createModule(.{
        .root_source_file = b.path("src/sim_cli.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "espresso_plant_core", .module = plant_mod },
        },
    });
    const cli_exe = b.addExecutable(.{
        .name = "espresso_sim_cli",
        .root_module = cli_mod,
    });
    b.installArtifact(cli_exe);

    const run_cli = b.addRunArtifact(cli_exe);
    const run_step = b.step("run", "Run all 5 espresso profile sweeps and print JSON metrics");
    run_step.dependOn(&run_cli.step);
}
