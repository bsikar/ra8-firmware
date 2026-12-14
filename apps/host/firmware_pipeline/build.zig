//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone pure Zig build and test graph for the firmware_pipeline host tool.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

fn addCliContractChecks(
    b: *std.Build,
    test_step: *std.Build.Step,
    label: []const u8,
    bin: std.Build.LazyPath,
    fixture: std.Build.LazyPath,
    empty_fixture: std.Build.LazyPath,
) void {
    const ok = std.Build.Step.Run.create(b, b.fmt("cli {s} success", .{label}));
    ok.addFileArg(bin);
    ok.addFileArg(fixture);
    ok.expectStdOutEqual("bytes=5\nzero=0\nerased=0\nfnv1a64=a430d84680aabd0b\nzig_xor8=62\nzig_stage=5a\n");
    test_step.dependOn(&ok.step);

    const usage = std.Build.Step.Run.create(b, b.fmt("cli {s} usage", .{label}));
    usage.addFileArg(bin);
    usage.expectExitCode(2);
    usage.expectStdErrEqual("usage: firmware_pipeline <firmware-image>\n");
    test_step.dependOn(&usage.step);

    const empty = std.Build.Step.Run.create(b, b.fmt("cli {s} empty", .{label}));
    empty.addFileArg(bin);
    empty.addFileArg(empty_fixture);
    empty.expectExitCode(2);
    empty.expectStdErrEqual("firmware_pipeline: empty image rejected\n");
    test_step.dependOn(&empty.step);

    const missing = std.Build.Step.Run.create(b, b.fmt("cli {s} missing", .{label}));
    missing.addFileArg(bin);
    missing.addArg("does-not-exist.bin");
    missing.expectExitCode(2);
    missing.expectStdErrEqual("firmware_pipeline: cannot read bounded input\n");
    test_step.dependOn(&missing.step);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const abi_types_mod = b.createModule(.{
        .root_source_file = b.path("zig/src/abi_types.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    const io_types_mod = b.createModule(.{
        .root_source_file = b.path("src/io_types.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    const c_mod = b.createModule(.{
        .root_source_file = b.path("src/c_support_root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    c_mod.link_libc = true;
    const c_lib = b.addLibrary(.{
        .name = "firmware_pipeline_c",
        .linkage = .static,
        .root_module = c_mod,
    });
    b.installArtifact(c_lib);

    const adapter_mod = b.createModule(.{
        .root_source_file = b.path("zig/src/adapter.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .pic = true,
    });
    adapter_mod.addImport("abi_types", abi_types_mod);
    const zig_lib = b.addLibrary(.{
        .name = "firmware_pipeline_zig",
        .linkage = .static,
        .root_module = adapter_mod,
    });
    zig_lib.bundle_compiler_rt = true;
    b.installArtifact(zig_lib);

    const zig_main_mod = b.createModule(.{
        .root_source_file = b.path("zig/src/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    zig_main_mod.addImport("abi_types", abi_types_mod);
    zig_main_mod.addImport("io_types", io_types_mod);
    zig_main_mod.addObjectFile(zig_lib.getEmittedBin());
    zig_main_mod.linkLibrary(c_lib);
    const zig_main_exe = b.addExecutable(.{
        .name = "firmware_pipeline_zig_main",
        .root_module = zig_main_mod,
    });
    b.installArtifact(zig_main_exe);

    const install_alias = b.addInstallBinFile(
        zig_main_exe.getEmittedBin(),
        b.fmt("firmware_pipeline{s}", .{target.result.exeFileExt()}),
    );
    b.getInstallStep().dependOn(&install_alias.step);

    b.step(
        "verify-host-artifact",
        "Check the emitted firmware_pipeline_zig_main architecture, deployment target, and system linkage",
    ).dependOn(ra8_build.addVerifyHostArtifactStep(b, zig_main_exe));

    const run_app = b.addRunArtifact(zig_main_exe);
    run_app.addPassthruArgs();
    b.step("run", "Run the firmware_pipeline CLI").dependOn(&run_app.step);

    const test_step = b.step("test", "Run firmware_pipeline Zig and CLI contract tests");

    {
        const cli_src_mod = b.createModule(.{
            .root_source_file = b.path("src/firmware_pipeline_cli.zig"),
            .target = target,
            .optimize = optimize,
        });
        const cli_mod = b.createModule(.{
            .root_source_file = b.path("tests/cli_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        cli_mod.addImport("cli", cli_src_mod);
        const cli_exe = b.addTest(.{
            .name = "test_firmware_pipeline_cli",
            .root_module = cli_mod,
        });
        const run_cli = b.addRunArtifact(cli_exe);
        ra8_build.configureHostTestRun(b, test_step, cli_exe, run_cli);
        test_step.dependOn(&run_cli.step);
    }

    {
        const io_src_mod = b.createModule(.{
            .root_source_file = b.path("src/firmware_pipeline_io.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        const io_mod = b.createModule(.{
            .root_source_file = b.path("tests/io_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        io_mod.addImport("io", io_src_mod);
        const io_exe = b.addTest(.{
            .name = "test_firmware_pipeline_io",
            .root_module = io_mod,
        });
        const run_io = b.addRunArtifact(io_exe);
        ra8_build.configureHostTestRun(b, test_step, io_exe, run_io);
        test_step.dependOn(&run_io.step);
    }

    {
        const abi_mod = b.createModule(.{
            .root_source_file = b.path("tests/abi_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        abi_mod.addImport("adapter", adapter_mod);
        const abi_exe = b.addTest(.{
            .name = "test_firmware_pipeline_abi",
            .root_module = abi_mod,
        });
        const run_abi = b.addRunArtifact(abi_exe);
        ra8_build.configureHostTestRun(b, test_step, abi_exe, run_abi);
        test_step.dependOn(&run_abi.step);
    }

    {
        const zig_test_mod = b.createModule(.{
            .root_source_file = b.path("zig/tests/native.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        zig_test_mod.addImport("adapter", adapter_mod);
        const zig_tests = b.addTest(.{
            .root_module = zig_test_mod,
        });
        const run_zig_tests = b.addRunArtifact(zig_tests);
        ra8_build.configureHostTestRun(b, test_step, zig_tests, run_zig_tests);
        test_step.dependOn(&run_zig_tests.step);
    }

    {
        const fixtures = b.addWriteFiles();
        const fixture = fixtures.add("cli_fixture.bin", "hello");
        const empty_fixture = fixtures.add("empty_fixture.bin", "");
        addCliContractChecks(b, test_step, "zig_main", zig_main_exe.getEmittedBin(), fixture, empty_fixture);

        const non_utf8 = b.addSystemCommand(&.{"bash"});
        non_utf8.setName("non-utf8 path contract");
        non_utf8.addFileArg(b.path("tests/check_non_utf8_parity.sh"));
        non_utf8.addArtifactArg(zig_main_exe);
        test_step.dependOn(&non_utf8.step);
    }
}
