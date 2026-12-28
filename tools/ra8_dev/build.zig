//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_dev`, the native Zig developer and check CLI
//! replacing `scripts/dev` CLIs (`ra8_apps`, `list_libs`, `scaffold`, `search`)
//! and `scripts/checks` gates (`audit_init_order`, `check_comment_format`,
//! `lint_targets`, `freestanding_static_checks`) under RA8FW-1580.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    const optimize = b.standardOptimizeOption(.{});

    const root_module = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const exe_module = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });
    exe_module.addImport("ra8_dev", root_module);

    const exe = b.addExecutable(.{
        .name = "ra8_dev",
        .root_module = exe_module,
    });
    b.installArtifact(exe);

    const run_cmd = b.addRunArtifact(exe);
    run_cmd.step.dependOn(b.getInstallStep());
    run_cmd.addPassthruArgs();
    b.step("run", "Run the ra8_dev CLI").dependOn(&run_cmd.step);

    const test_module = b.createModule(.{
        .root_source_file = b.path("tests/dev_tools.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_module.addImport("ra8_dev", root_module);
    const unit_tests = b.addTest(.{ .root_module = test_module });

    const test_step = b.step("test", "Run ra8_dev unit tests");
    const run_tests = b.addRunArtifact(unit_tests);
    ra8_build.configureHostTestRun(b, test_step, unit_tests, run_tests);
    test_step.dependOn(&run_tests.step);
    for ([_][]const u8{ "src/fs_util.zig", "src/scaffold.zig", "src/audit_init.zig" }) |src_root| {
        const m = b.createModule(.{
            .root_source_file = b.path(src_root),
            .target = target,
            .optimize = optimize,
        });
        const t = b.addTest(.{ .root_module = m });
        const run_unit = b.addRunArtifact(t);
        ra8_build.configureHostTestRun(b, test_step, t, run_unit);
        test_step.dependOn(&run_unit.step);
    }
}
