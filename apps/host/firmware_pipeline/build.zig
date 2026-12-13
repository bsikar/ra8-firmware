//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone pure Zig build and test graph for the firmware_pipeline host tool.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

fn translateHeaders(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    core_include_dir: std.Build.LazyPath,
    name: []const u8,
    includes: []const u8,
) *std.Build.Module {
    const header = b.addWriteFiles().add(name, includes);
    const translator: Translator = .init(b.dependency("translate_c", .{}), .{
        .c_source_file = header,
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    translator.defineCMacro("static_assert", "_Static_assert");
    translator.defineCMacro("alignof", "_Alignof");
    translator.addIncludePath(b.path("inc"));
    translator.addIncludePath(b.path("src"));
    translator.addIncludePath(core_include_dir);
    return translator.mod;
}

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

    const core_include_dir = b.dependency("ra8_core", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_core_zig").getEmittedIncludeTree();

    const io_internal_h = translateHeaders(b, target, optimize, core_include_dir, "firmware_pipeline_io_c.h",
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "firmware_pipeline_io_internal.h"
        \\
    );

    const c_mod = b.createModule(.{
        .root_source_file = b.path("src/c_support_root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    c_mod.link_libc = true;
    c_mod.addImport("io_c", io_internal_h);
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
    adapter_mod.addImport("firmware_pipeline_h", translateHeaders(b, target, optimize, core_include_dir, "firmware_pipeline_c.h",
        \\#include "firmware_pipeline.h"
        \\
    ));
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
    zig_main_mod.addImport("firmware_pipeline_main_h", translateHeaders(b, target, optimize, core_include_dir, "firmware_pipeline_main_c.h",
        \\#include "firmware_pipeline.h"
        \\#include "firmware_pipeline_io_internal.h"
        \\
    ));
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
        const cli_hdr = b.addWriteFiles().add("fp_cli_test_c.h",
            \\#include <stdbool.h>
            \\#include "firmware_pipeline_cli_internal.h"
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

        const cli_mod = b.createModule(.{
            .root_source_file = b.path("tests/cli_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        cli_mod.addImport("c", cli_t.mod);
        cli_mod.linkLibrary(c_lib);
        const cli_exe = b.addTest(.{
            .name = "test_firmware_pipeline_cli",
            .root_module = cli_mod,
        });
        const run_cli = b.addRunArtifact(cli_exe);
        ra8_build.configureHostTestRun(b, test_step, cli_exe, run_cli);
        test_step.dependOn(&run_cli.step);
    }

    {
        const io_hdr = b.addWriteFiles().add("fp_io_test_c.h",
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include <stdio.h>
            \\#include "firmware_pipeline_io_internal.h"
            \\
        );
        const io_t: Translator = .init(b.dependency("translate_c", .{}), .{
            .c_source_file = io_hdr,
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .default_init = true,
        });
        io_t.defineCMacro("static_assert", "_Static_assert");
        io_t.defineCMacro("alignas", "_Alignas");
        io_t.defineCMacro("alignof", "_Alignof");
        io_t.defineCMacro("nullptr", "((void*)0)");
        io_t.addIncludePath(b.path("src"));
        io_t.addIncludePath(core_include_dir);

        const io_mod = b.createModule(.{
            .root_source_file = b.path("tests/io_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        io_mod.addImport("c", io_t.mod);
        io_mod.linkLibrary(c_lib);
        const io_exe = b.addTest(.{
            .name = "test_firmware_pipeline_io",
            .root_module = io_mod,
        });
        const run_io = b.addRunArtifact(io_exe);
        ra8_build.configureHostTestRun(b, test_step, io_exe, run_io);
        test_step.dependOn(&run_io.step);
    }

    {
        const abi_hdr = b.addWriteFiles().add("fp_abi_test_c.h",
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include "firmware_pipeline.h"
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

        const abi_mod = b.createModule(.{
            .root_source_file = b.path("tests/abi_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        abi_mod.addImport("c", abi_t.mod);
        abi_mod.addObjectFile(zig_lib.getEmittedBin());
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
