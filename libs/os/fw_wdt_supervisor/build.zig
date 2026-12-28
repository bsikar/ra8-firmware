//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_wdt_supervisor`: pure-Zig watchdog supervisor module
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

    const api_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/abi.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_wdt_supervisor", .module = sup_mod }},
    });

    const test_step = b.step("test", "Run Zig fw_wdt_supervisor tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = core_mod })).step);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = api_test_mod })).step);
}
