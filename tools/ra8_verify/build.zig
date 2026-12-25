//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone pure-Zig 0.17.0 build graph for `ra8_verify` (RFC 0002 Rev 2 §2):
//! unified `<app>/verify.zon` schema, `hil.conf` converter, `check-parity`,
//! `manifest export-json`, `diff-legacy`, and `affected` closure engine.

const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});

    const lib_module = b.addModule("ra8_verify", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const exe_module = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });
    exe_module.addImport("ra8_verify", lib_module);

    const exe = b.addExecutable(.{
        .name = "ra8_verify",
        .root_module = exe_module,
    });
    b.installArtifact(exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();
    b.step("run", "Run the ra8_verify CLI").dependOn(&run_cmd.step);

    const test_module = b.createModule(.{
        .root_source_file = b.path("tests/verify_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_module.addImport("ra8_verify", lib_module);

    const unit_tests = b.addTest(.{
        .root_module = test_module,
    });
    const run_tests = b.addRunArtifact(unit_tests);
    b.step("test", "Run ra8_verify unit tests").dependOn(&run_tests.step);
}
