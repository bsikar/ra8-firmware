//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone freestanding Zig 0.17.0 build graph for `fw_diag`: zero-heap
//! interactive diagnostics shell (`RA8FW-1812`).

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_freestanding = target.result.os.tag == .freestanding;

    const fw_log_mod = b.dependency("fw_log", .{
        .target = target,
        .optimize = optimize,
    }).module("fw_log");

    const mod = b.addModule("fw_diag", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_log", .module = fw_log_mod }},
    });

    const lib = b.addLibrary(.{
        .name = "fw_diag",
        .linkage = .static,
        .root_module = mod,
    });
    lib.bundle_compiler_rt = !is_freestanding;
    if (!is_freestanding) lib.root_module.pic = true;
    lib.link_function_sections = true;
    lib.link_data_sections = true;
    b.installArtifact(lib);

    const test_step = b.step("test", "Run fw_diag unit and integration tests");

    const unit_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "fw_log", .module = fw_log_mod }},
    });
    const unit_tests = b.addTest(.{ .root_module = unit_mod });
    const run_unit = b.addRunArtifact(unit_tests);
    ra8_build.configureHostTestRun(b, test_step, unit_tests, run_unit);
    test_step.dependOn(&run_unit.step);

    const integ_mod = b.createModule(.{
        .root_source_file = b.path("tests/shell_integration_test.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{
            .{ .name = "fw_diag", .module = unit_mod },
            .{ .name = "fw_log", .module = fw_log_mod },
        },
    });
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
    const cm85_fw_log = b.dependency("fw_log", .{
        .target = cm85_target,
        .optimize = .ReleaseSmall,
    }).module("fw_log");
    const cm85_mod = b.createModule(.{
        .root_source_file = b.path("src/root.zig"),
        .target = cm85_target,
        .optimize = .ReleaseSmall,
        .imports = &.{.{ .name = "fw_log", .module = cm85_fw_log }},
    });
    const check_freestanding = b.step("check-freestanding", "Verify freestanding Cortex-M85 compilation");
    check_freestanding.dependOn(&b.addObject(.{
        .name = "fw_diag_cm85_check",
        .root_module = cm85_mod,
    }).step);
}
