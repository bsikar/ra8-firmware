//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone pure Zig build and test graph for the firmware_fingerprint CLI.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const lib_mod = b.createModule(.{
        .root_source_file = b.path("src/lib.zig"),
        .target = target,
        .optimize = optimize,
    });

    const exe_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });
    exe_mod.addImport("firmware_fingerprint", lib_mod);

    const exe = b.addExecutable(.{
        .name = "firmware_fingerprint",
        .root_module = exe_mod,
    });
    b.installArtifact(exe);

    b.step(
        "verify-host-artifact",
        "Check the emitted firmware_fingerprint architecture, deployment target, and system linkage",
    ).dependOn(ra8_build.addVerifyHostArtifactStep(b, exe));

    const run_cli = b.addRunArtifact(exe);
    run_cli.addPassthruArgs();
    b.step("run", "Run the firmware_fingerprint CLI").dependOn(&run_cli.step);

    const test_step = b.step("test", "Run firmware_fingerprint Zig unit and CLI contract tests");

    const unit_mod = b.createModule(.{
        .root_source_file = b.path("tests/fingerprint_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    unit_mod.addImport("firmware_fingerprint", lib_mod);
    const unit_tests = b.addTest(.{
        .root_module = unit_mod,
    });
    const run_unit_tests = b.addRunArtifact(unit_tests);
    ra8_build.configureHostTestRun(b, test_step, unit_tests, run_unit_tests);
    test_step.dependOn(&run_unit_tests.step);
    const lib_inline_tests = b.addTest(.{ .root_module = lib_mod });
    const run_lib_inline = b.addRunArtifact(lib_inline_tests);
    ra8_build.configureHostTestRun(b, test_step, lib_inline_tests, run_lib_inline);
    test_step.dependOn(&run_lib_inline.step);

    const fixture = b.addWriteFiles().add("fixture.bin", "hello");
    const cli_smoke = b.addRunArtifact(exe);
    cli_smoke.setName("cli firmware_fingerprint smoke");
    cli_smoke.addFileArg(fixture);
    cli_smoke.expectStdOutEqual("bytes=5\nfnv1a64=a430d84680aabd0b\n");
    test_step.dependOn(&cli_smoke.step);

    const cli_usage = b.addRunArtifact(exe);
    cli_usage.setName("cli firmware_fingerprint usage");
    cli_usage.expectExitCode(2);
    cli_usage.expectStdErrEqual("usage: firmware_fingerprint <firmware-image>\n");
    test_step.dependOn(&cli_usage.step);

    const cli_extra = b.addRunArtifact(exe);
    cli_extra.setName("cli firmware_fingerprint extra args");
    cli_extra.addArgs(&.{ "one", "two" });
    cli_extra.expectExitCode(2);
    cli_extra.expectStdErrEqual("usage: firmware_fingerprint <firmware-image>\n");
    test_step.dependOn(&cli_extra.step);

    const cli_missing = b.addRunArtifact(exe);
    cli_missing.setName("cli firmware_fingerprint missing file");
    cli_missing.addArg("does-not-exist-firmware-fingerprint.bin");
    cli_missing.expectExitCode(2);
    cli_missing.expectStdErrEqual("firmware_fingerprint: does-not-exist-firmware-fingerprint.bin: No such file or directory\n");
    test_step.dependOn(&cli_missing.step);
}
