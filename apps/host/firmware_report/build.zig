//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone pure Zig build and test graph for the firmware_report host CLI.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const core_include_dir = b.dependency("ra8_core", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_core_zig").getEmittedIncludeTree();

    const c_mod = b.createModule(.{
        .root_source_file = b.path("src/firmware_report_cli.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    c_mod.link_libc = true;
    const c_lib = b.addLibrary(.{
        .name = "firmware_report_c",
        .linkage = .static,
        .root_module = c_mod,
    });
    b.installArtifact(c_lib);

    const abi_mod = b.createModule(.{
        .root_source_file = b.path("zig/src/abi.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    const provider_lib = b.addLibrary(.{
        .name = "firmware_report_provider",
        .linkage = .static,
        .root_module = abi_mod,
    });
    provider_lib.bundle_compiler_rt = true;
    const install_provider = b.addInstallArtifact(provider_lib, .{});
    b.getInstallStep().dependOn(&install_provider.step);
    b.step("library", "Build and install the pure Zig firmware_report_provider archive").dependOn(&install_provider.step);

    const exe_mod = b.createModule(.{
        .root_source_file = b.path("zig/src/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    exe_mod.addImport("abi", abi_mod);
    exe_mod.addObjectFile(provider_lib.getEmittedBin());
    exe_mod.linkLibrary(c_lib);
    const exe = b.addExecutable(.{
        .name = "firmware_report",
        .root_module = exe_mod,
    });
    b.installArtifact(exe);

    b.step(
        "verify-host-artifact",
        "Check the emitted firmware_report architecture, deployment target, and system linkage",
    ).dependOn(ra8_build.addVerifyHostArtifactStep(b, exe));

    const run_cli = b.addRunArtifact(exe);
    run_cli.addPassthruArgs();
    b.step("run", "Run the firmware_report CLI").dependOn(&run_cli.step);

    const test_step = b.step("test", "Run firmware_report Zig and CLI contract tests");

    {
        const cli_hdr = b.addWriteFiles().add("fr_cli_test_c.h",
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include "firmware_report_cli_internal.h"
            \\
        );
        const cli_t: Translator = .init(b.dependency("translate_c", .{}), .{
            .c_source_file = cli_hdr,
            .target = target,
            .optimize = optimize,
            .link_libc = false,
            .default_init = true,
        });
        cli_t.defineCMacro("static_assert", "_Static_assert");
        cli_t.defineCMacro("alignas", "_Alignas");
        cli_t.defineCMacro("alignof", "_Alignof");
        cli_t.defineCMacro("nullptr", "((void*)0)");
        cli_t.addIncludePath(b.path("src"));
        cli_t.addIncludePath(core_include_dir);

        const cli_test_mod = b.createModule(.{
            .root_source_file = b.path("tests/cli_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        cli_test_mod.addImport("c", cli_t.mod);
        cli_test_mod.linkLibrary(c_lib);
        const cli_test_exe = b.addTest(.{
            .name = "test_firmware_report_cli",
            .root_module = cli_test_mod,
        });
        const run_cli_tests = b.addRunArtifact(cli_test_exe);
        ra8_build.configureHostTestRun(b, test_step, cli_test_exe, run_cli_tests);
        test_step.dependOn(&run_cli_tests.step);
    }

    {
        const abi_hdr = b.addWriteFiles().add("fr_abi_test_c.h",
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include "firmware_report.h"
            \\
        );
        const abi_t: Translator = .init(b.dependency("translate_c", .{}), .{
            .c_source_file = abi_hdr,
            .target = target,
            .optimize = optimize,
            .link_libc = false,
            .default_init = true,
        });
        abi_t.defineCMacro("static_assert", "_Static_assert");
        abi_t.defineCMacro("alignas", "_Alignas");
        abi_t.defineCMacro("alignof", "_Alignof");
        abi_t.defineCMacro("nullptr", "((void*)0)");
        abi_t.addIncludePath(b.path("inc"));

        const abi_test_mod = b.createModule(.{
            .root_source_file = b.path("tests/abi_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        abi_test_mod.addImport("c", abi_t.mod);
        abi_test_mod.addObjectFile(provider_lib.getEmittedBin());
        const abi_test_exe = b.addTest(.{
            .name = "test_firmware_report_abi",
            .root_module = abi_test_mod,
        });
        const run_abi_tests = b.addRunArtifact(abi_test_exe);
        ra8_build.configureHostTestRun(b, test_step, abi_test_exe, run_abi_tests);
        test_step.dependOn(&run_abi_tests.step);
    }

    {
        const zig_test_mod = b.createModule(.{
            .root_source_file = b.path("zig/tests/report_test.zig"),
            .target = target,
            .optimize = optimize,
        });
        zig_test_mod.addImport("abi", abi_mod);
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
        const cli_ok = b.addRunArtifact(exe);
        cli_ok.setName("cli firmware_report success");
        cli_ok.addFileArg(fixture);
        cli_ok.expectStdOutEqual("bytes=5\nzero=0\nerased=0\nfnv1a64=a430d84680aabd0b\n");
        test_step.dependOn(&cli_ok.step);

        const cli_usage = b.addRunArtifact(exe);
        cli_usage.setName("cli firmware_report usage");
        cli_usage.expectExitCode(2);
        cli_usage.expectStdErrEqual("usage: firmware_report <firmware-image>\n");
        test_step.dependOn(&cli_usage.step);

        const cli_extra = b.addRunArtifact(exe);
        cli_extra.setName("cli firmware_report extra args");
        cli_extra.addArgs(&.{ "a", "b" });
        cli_extra.expectExitCode(2);
        cli_extra.expectStdErrEqual("usage: firmware_report <firmware-image>\n");
        test_step.dependOn(&cli_extra.step);

        const cli_missing = b.addRunArtifact(exe);
        cli_missing.setName("cli firmware_report missing");
        cli_missing.addArg("does-not-exist.bin");
        cli_missing.expectExitCode(2);
        cli_missing.expectStdErrEqual("firmware_report: cannot open input\n");
        test_step.dependOn(&cli_missing.step);
    }
}
