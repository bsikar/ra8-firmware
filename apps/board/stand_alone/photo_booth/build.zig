//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit test build for `apps/board/stand_alone/photo_booth` effects and state logic.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const booth_state_mod = b.createModule(.{
        .root_source_file = b.path("src/booth_state.zig"),
        .target = target,
        .optimize = optimize,
    });
    const test_mod = b.createModule(.{
        .root_source_file = b.path("tests/photo_booth_test.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "booth_state", .module = booth_state_mod }},
    });

    const tests = b.addTest(.{ .root_module = test_mod });
    const run_tests = b.addRunArtifact(tests);
    const test_step = b.step("test", "Run photo_booth host unit tests");
    test_step.dependOn(&run_tests.step);
}
