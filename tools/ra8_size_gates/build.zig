//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Native Zig stack-usage (.su + ELF .stack_sizes) and ELF size-report gates
//! (`RA8FW-1494`, `RA8FW-1495`).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    const optimize = b.standardOptimizeOption(.{});

    const exe = b.addExecutable(.{
        .name = "ra8_size_gates",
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
    b.step("run", "Run stack-usage or app-sizes gate").dependOn(&run_tool.step);

    const test_mod = b.createModule(.{
        .root_source_file = b.path("tests/size_gates.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_mod.addImport("gates_lib", b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    }));
    const unit_tests = b.addTest(.{ .root_module = test_mod });
    const test_step = b.step("test", "Run ra8_size_gates unit tests");
    const run_tests = b.addRunArtifact(unit_tests);
    ra8_build.configureHostTestRun(b, test_step, unit_tests, run_tests);
    test_step.dependOn(&run_tests.step);
    for ([_][]const u8{ "src/app_sizes.zig", "src/stack_usage.zig" }) |src_root| {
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
