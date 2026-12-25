//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 package for the first-party bounded-memory
//! XZ/LZMA2 decoder (`apps/shared_libs/fw_xz`), replacing `xz_embedded`.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    // Public Zig module (`@import("fw_xz")`) for direct freestanding Zig callers.
    const fw_xz_mod = b.addModule("fw_xz", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    // Host test suite: unit, corpus, unarch_xz fixture parity, ARM/Thumb BCJ,
    // header/index/footer/LZMA2 edge cases, budget limits, and fuzzing.
    const test_step = b.step("test", "Run fw_xz unit, corpus, parity, BCJ, edge, and fuzz tests");

    const unarch_fixtures_mod = b.createModule(.{
        .root_source_file = b.path("../fw_unarch/tests/unarch_xz_fixture.zig"),
        .target = target,
        .optimize = optimize,
    });

    const core_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/fw_xz_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    core_test_mod.addImport("fw_xz", fw_xz_mod);
    core_test_mod.addImport("unarch_fixtures", unarch_fixtures_mod);
    const core_tests = b.addTest(.{ .root_module = core_test_mod });
    test_step.dependOn(&b.addRunArtifact(core_tests).step);

    const edge_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/fw_xz_edge_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    edge_test_mod.addImport("fw_xz", fw_xz_mod);
    edge_test_mod.addImport("unarch_fixtures", unarch_fixtures_mod);
    const edge_tests = b.addTest(.{ .root_module = edge_test_mod });
    test_step.dependOn(&b.addRunArtifact(edge_tests).step);

    const fuzz_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/fw_xz_fuzz_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    fuzz_test_mod.addImport("fw_xz", fw_xz_mod);
    fuzz_test_mod.addImport("unarch_fixtures", unarch_fixtures_mod);
    const fuzz_tests = b.addTest(.{ .root_module = fuzz_test_mod });
    test_step.dependOn(&b.addRunArtifact(fuzz_tests).step);

    const inline_tests = b.addTest(.{ .root_module = fw_xz_mod });
    test_step.dependOn(&b.addRunArtifact(inline_tests).step);
}
