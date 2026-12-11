//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone Zig build and test graph for the firmware_fingerprint Rust CLI.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const is_release = optimize != .debug;
    const profile_dir = if (is_release) "release" else "debug";
    const exe_name = b.fmt("firmware_fingerprint{s}", .{target.result.exeFileExt()});

    const cargo_build = b.addSystemCommand(&.{
        "cargo",
        "build",
        "--quiet",
        "--locked",
        "--offline",
    });
    cargo_build.setName("cargo build firmware_fingerprint");
    if (is_release) cargo_build.addArg("--release");
    cargo_build.addArg("--manifest-path");
    cargo_build.addFileArg(b.path("Cargo.toml"));
    cargo_build.addFileInput(b.path("Cargo.lock"));
    cargo_build.addFileInput(b.path("src/lib.rs"));
    cargo_build.addFileInput(b.path("src/main.rs"));
    cargo_build.addArg("--target-dir");
    const target_dir = cargo_build.addOutputDirectoryArg2("cargo-target", .{});

    const built_bin = target_dir.path(b, b.fmt("{s}/{s}", .{ profile_dir, exe_name }));
    const install_bin = b.addInstallBinFile(built_bin, exe_name);
    b.getInstallStep().dependOn(&install_bin.step);

    const run_cli = std.Build.Step.Run.create(b, "run firmware_fingerprint");
    run_cli.addFileArg(built_bin);
    run_cli.addPassthruArgs();
    b.step("run", "Run the firmware_fingerprint CLI").dependOn(&run_cli.step);

    const test_step = b.step("test", "Run firmware_fingerprint Cargo and CLI smoke tests");

    const cargo_test_target = b.root.joinString(b.allocator, ".zig-cache/cargo-test-target") catch @panic("OOM");
    const cargo_test = b.addSystemCommand(&.{
        "cargo",
        "test",
        "--locked",
        "--offline",
        "--manifest-path",
    });
    cargo_test.setName("cargo test firmware_fingerprint");
    cargo_test.addFileArg(b.path("Cargo.toml"));
    cargo_test.addArgs(&.{ "--target-dir", cargo_test_target });
    cargo_test.has_side_effects = true;
    test_step.dependOn(&cargo_test.step);

    const fixture = b.addWriteFiles().add("fixture.bin", "hello");
    const cli_smoke = std.Build.Step.Run.create(b, "cli firmware_fingerprint smoke");
    cli_smoke.addFileArg(built_bin);
    cli_smoke.addFileArg(fixture);
    cli_smoke.expectStdOutEqual("bytes=5\nfnv1a64=a430d84680aabd0b\n");
    test_step.dependOn(&cli_smoke.step);

    const cli_usage = std.Build.Step.Run.create(b, "cli firmware_fingerprint usage");
    cli_usage.addFileArg(built_bin);
    cli_usage.expectExitCode(2);
    cli_usage.expectStdErrEqual("usage: firmware_fingerprint <firmware-image>\n");
    test_step.dependOn(&cli_usage.step);
}
