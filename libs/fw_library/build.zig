//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Self-contained build graph for `fw_library` (RA8FW-1780..1786):
//! incremental full-text search index, phrase/prefix book search, CRC-32
//! journaled annotations store, reading statistics, and Markdown/JSON
//! export & import. Pure freestanding zero-heap Zig with zero cross-lib deps.

const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const fw_library_mod = b.addModule("fw_library", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const lib_artifact = b.addLibrary(.{
        .name = "fw_library",
        .linkage = .static,
        .root_module = fw_library_mod,
    });
    lib_artifact.bundle_compiler_rt = lib_artifact.root_module.resolved_target.?.result.os.tag != .freestanding;
    b.installArtifact(lib_artifact);

    const test_step = b.step("test", "Run all fw_library unit, integration, and stress tests");

    const unit_tests = b.addTest(.{ .root_module = fw_library_mod });
    const run_unit_tests = b.addRunArtifact(unit_tests);
    test_step.dependOn(&run_unit_tests.step);

    const suite_mod = b.createModule(.{
        .root_source_file = b.path("tests/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "fw_library", .module = fw_library_mod },
        },
    });
    const suite_tests = b.addTest(.{ .root_module = suite_mod });
    const run_suite_tests = b.addRunArtifact(suite_tests);
    test_step.dependOn(&run_suite_tests.step);
}
