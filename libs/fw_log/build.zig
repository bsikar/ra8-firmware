//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 build graph for `fw_log`: structured
//! ring-buffer kernel logger, persistent crashdump recorder, and power governor.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_freestanding = target.result.os.tag == .freestanding;

    const mod = b.addModule("fw_log", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });

    const lib = b.addLibrary(.{
        .name = "fw_log",
        .linkage = .static,
        .root_module = mod,
    });
    lib.bundle_compiler_rt = !is_freestanding;
    if (!is_freestanding) lib.root_module.pic = true;
    lib.link_function_sections = true;
    lib.link_data_sections = true;
    b.installArtifact(lib);

    const test_step = b.step("test", "Run fw_log unit and integration tests");

    const unit_tests = b.addTest(.{
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/root.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    const run_unit = b.addRunArtifact(unit_tests);
    ra8_build.configureHostTestRun(b, test_step, unit_tests, run_unit);
    test_step.dependOn(&run_unit.step);

    const fw_log_test_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    const integ_mod = b.createModule(.{
        .root_source_file = b.path("tests/integration_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    integ_mod.addImport("fw_log", fw_log_test_mod);
    const integ_tests = b.addTest(.{ .root_module = integ_mod });
    const run_integ = b.addRunArtifact(integ_tests);
    ra8_build.configureHostTestRun(b, test_step, integ_tests, run_integ);
    test_step.dependOn(&run_integ.step);

    const cm85_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const cm85_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    });
    const check_freestanding = b.step("check-freestanding", "Verify freestanding Cortex-M85 compilation");
    check_freestanding.dependOn(&b.addObject(.{
        .name = "fw_log_cm85_check",
        .root_module = cm85_mod,
    }).step);
}
