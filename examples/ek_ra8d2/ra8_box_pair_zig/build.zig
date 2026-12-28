//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone Zig build and test graph for `ra8_box_pair_zig`, exercising
//! the pure-Zig `fw_box` module against `vectors.json`.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    // Freestanding Cortex-M85 archive verifying bare-metal compilation with zero OS deps.
    const arm_target = b.resolveTargetQuery(.{
        .cpu_arch = .thumb,
        .os_tag = .freestanding,
        .abi = .eabihf,
        .cpu_model = .{ .explicit = &std.Target.arm.cpu.cortex_m85 },
    });
    const arm_box = b.dependency("fw_box", .{
        .target = arm_target,
        .optimize = .ReleaseSmall,
    }).module("fw_box");
    const arm_helpers = b.dependency("ra8_example_helpers", .{
        .target = arm_target,
        .optimize = .ReleaseSmall,
    }).module("example_helpers");
    arm_helpers.addImport("fw_box", arm_box);

    const arm_mod = b.createModule(.{
        .root_source_file = b.path("src/lib.zig"),
        .target = arm_target,
        .optimize = .ReleaseSmall,
        .single_threaded = true,
        .imports = &.{.{ .name = "example_helpers", .module = arm_helpers }},
    });
    const arm_lib = b.addLibrary(.{
        .name = "ra8_box_pair_zig",
        .linkage = .static,
        .root_module = arm_mod,
    });
    arm_lib.bundle_compiler_rt = true;
    const install_arm = b.addInstallArtifact(arm_lib, .{});
    b.getInstallStep().dependOn(&install_arm.step);
    b.step("arm-lib", "Build freestanding Cortex-M85 libra8_box_pair_zig.a").dependOn(&install_arm.step);

    // Host parity and native fw_box execution tests.
    const host_box = b.dependency("fw_box", .{
        .target = target,
        .optimize = optimize,
    }).module("fw_box");
    const host_helpers = b.dependency("ra8_example_helpers", .{
        .target = target,
        .optimize = optimize,
    }).module("example_helpers");
    host_helpers.addImport("fw_box", host_box);

    const host_lib_mod = b.createModule(.{
        .root_source_file = b.path("src/lib.zig"),
        .target = target,
        .optimize = optimize,
        .imports = &.{.{ .name = "example_helpers", .module = host_helpers }},
    });

    const test_mod = b.createModule(.{
        .root_source_file = b.path("tests/vectors.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    test_mod.addImport("ra8_box_pair_zig", host_lib_mod);
    test_mod.addAnonymousImport("vectors_json", .{
        .root_source_file = b.path("vectors.json"),
    });

    const tests = b.addTest(.{ .root_module = test_mod });
    const run_tests = b.addRunArtifact(tests);
    const test_step = b.step("test", "Verify ra8_box_pair_zig vectors.json parity and fw_box execution");
    ra8_build.configureHostTestRun(b, test_step, tests, run_tests);
    test_step.dependOn(&run_tests.step);
    test_step.dependOn(&arm_lib.step);
}
