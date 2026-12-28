//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `ra8_gen` (RA8FW-1579): native Zig generators replacing
//! `scripts/gen/*` (SBOM, pinouts, driver status, blue-noise dither mask,
//! chapter map, ereader golden gate, widget icons, and test fixtures).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    const optimize = b.standardOptimizeOption(.{});

    const exe = b.addExecutable(.{
        .name = "ra8_gen",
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
    b.step("run", "Run ra8_gen subcommands").dependOn(&run_tool.step);

    const lib_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const test_mod = b.createModule(.{
        .root_source_file = b.path("tests/core_gen.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_mod.addImport("ra8_gen", lib_mod);
    const unit_tests = b.addTest(.{ .root_module = test_mod });

    const test_step = b.step("test", "Run ra8_gen unit tests");
    const run_tests = b.addRunArtifact(unit_tests);
    ra8_build.configureHostTestRun(b, test_step, unit_tests, run_tests);
    test_step.dependOn(&run_tests.step);
    for ([_][]const u8{ "src/atlas_verify.zig", "src/bluenoise_mask.zig", "src/crash_decode.zig" }) |src_root| {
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
