//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig build-path, file-size, SG-veneer, freestanding-runtime, and
//! tool-version checks (`RA8FW-1497`).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    const optimize = b.standardOptimizeOption(.{});

    const exe = b.addExecutable(.{
        .name = "ra8_build_checks",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/main.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    b.installArtifact(exe);

    const run_tool = b.addRunArtifact(exe);
    run_tool.step.dependOn(b.getInstallStep());
    run_tool.addPassthruArgs();
    b.step("run", "Run native build checks").dependOn(&run_tool.step);

    const test_mod = b.createModule(.{
        .root_source_file = b.path("tests/checks_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_mod.addImport("checks_lib", b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    }));
    const unit_tests = b.addTest(.{ .root_module = test_mod });
    const test_step = b.step("test", "Run ra8_build_checks unit tests");
    const run_tests = b.addRunArtifact(unit_tests);
    ra8_build.configureHostTestRun(b, test_step, unit_tests, run_tests);
    test_step.dependOn(&run_tests.step);
}
