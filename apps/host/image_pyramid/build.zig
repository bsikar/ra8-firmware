//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    // Default target comes from the shared host probe so a native arm64 macOS
    // build links Zig's bundled libSystem stub instead of the SDK's (RA8FW-330).
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    const optimize = b.standardOptimizeOption(.{});
    const app_module = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });

    const jpeg = b.dependency("fw_jpeg", .{ .target = target, .optimize = optimize });
    app_module.addImport("fw_jpeg", jpeg.module("fw_jpeg"));
    app_module.linkLibrary(jpeg.artifact("fw_jpeg"));

    const core = b.dependency("fw_core", .{ .target = target, .optimize = optimize });
    app_module.linkLibrary(core.artifact("fw_core_zig"));

    const arch = b.dependency("fw_arch_armv8m", .{ .target = target, .optimize = optimize });
    app_module.linkLibrary(arch.artifact("fw_arch_armv8m"));
    app_module.link_libc = true;

    const executable = b.addExecutable(.{ .name = "image_pyramid", .root_module = app_module });
    b.installArtifact(executable);

    // Reading the emitted image back is what turns "the link exited zero" into
    // evidence about the Mach-O the RA8FW-330 rule is actually about.
    b.step(
        "verify-host-artifact",
        "Check the emitted binary's architecture, deployment target and libSystem linkage (RA8FW-330)",
    ).dependOn(ra8_build.addVerifyHostArtifactStep(b, executable));

    const run_app = b.addRunArtifact(executable);
    run_app.addPassthruArgs();
    b.step("run", "Create deliberately degraded JPEG levels").dependOn(&run_app.step);

    const test_module = b.createModule(.{
        .root_source_file = b.path("tests/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_module.addImport("image_pyramid", app_module);
    const tests = b.addTest(.{ .root_module = test_module });

    const test_step = b.step("test", "Run image pyramid tests");
    const run_tests = b.addRunArtifact(tests);
    // Integration fixtures use package-relative paths, so keep cwd on the
    // package root even when invoked via --build-file from repo root.
    run_tests.setCwd(b.path("."));
    ra8_build.configureHostTestRun(b, test_step, tests, run_tests);
    test_step.dependOn(&run_tests.step);
}
