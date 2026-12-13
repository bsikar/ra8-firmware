//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone Zig build and test graph for the alphabet_soup host CLI.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

const first_party_flags = [_][]const u8{
    "-std=gnu23",
    "-Wall",
    "-Wextra",
    "-Werror",
    "-Wformat=2",
    "-Wconversion",
    "-Wsign-conversion",
    "-Wstrict-prototypes",
    "-Wmissing-prototypes",
    "-DRA8_OFF_TARGET",
};

const posix_port_sources = [_][]const u8{
    "fw_if_fs_posix.c",
    "fw_if_fs_posix_bind.c",
    "fw_if_fs_posix_common.c",
    "fw_if_fs_posix_stream.c",
    "ra8_host.c",
    "ra8_io_stream_posix.c",
};

const Deps = struct {
    if_lib: *std.Build.Step.Compile,
    io_lib: *std.Build.Step.Compile,
    mem_lib: *std.Build.Step.Compile,
    core_lib: *std.Build.Step.Compile,
    arch_lib: *std.Build.Step.Compile,
};

fn configureCommonModule(b: *std.Build, mod: *std.Build.Module, deps: Deps) void {
    mod.link_libc = true;
    mod.addIncludePath(b.path("inc"));
    mod.addIncludePath(b.path("src"));
    mod.addIncludePath(b.path("../../../port/posix/inc"));
    mod.addIncludePath(b.path("../../../port/posix/src"));
    mod.linkLibrary(deps.if_lib);
    mod.linkLibrary(deps.io_lib);
    mod.linkLibrary(deps.mem_lib);
    mod.linkLibrary(deps.core_lib);
    mod.linkLibrary(deps.arch_lib);
    mod.addCSourceFiles(.{
        .root = b.path("../../../port/posix/src"),
        .files = &posix_port_sources,
        .flags = &first_party_flags,
    });
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const deps = Deps{
        .if_lib = b.dependency("ra8_if", .{
            .target = target,
            .optimize = optimize,
        }).artifact("if"),
        .io_lib = b.dependency("ra8_io", .{
            .target = target,
            .optimize = optimize,
            .units = "stream",
        }).artifact("ra8_io"),
        .mem_lib = b.dependency("ra8_mem", .{
            .target = target,
            .optimize = optimize,
        }).artifact("ra8_mem"),
        .core_lib = b.dependency("ra8_core", .{
            .target = target,
            .optimize = optimize,
        }).artifact("ra8_core_zig"),
        .arch_lib = b.dependency("ra8_arch", .{
            .target = target,
            .optimize = optimize,
        }).artifact("ra8_arch"),
    };

    const soup_hdr = b.addWriteFiles().add("alphabet_soup_test_c.h",
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdlib.h>
        \\#include <unistd.h>
        \\#include "alphabet_soup.h"
        \\#include "alphabet_soup_cli_internal.h"
        \\#include "fw_if_fs.h"
        \\#include "fw_if_fs_posix.h"
        \\#include "fw_if_fs_types.h"
        \\#include "ra8_host.h"
        \\#include "ra8_err.h"
        \\#include "ra8_io_stream.h"
        \\#include "ra8_io_stream_posix.h"
        \\#include "ra8_io_stream_ram.h"
        \\
    );
    const soup_translator: Translator = .init(b.dependency("translate_c", .{}), .{
        .c_source_file = soup_hdr,
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .default_init = true,
    });
    soup_translator.defineCMacro("RA8_OFF_TARGET", "1");
    soup_translator.defineCMacro("static_assert", "_Static_assert");
    soup_translator.defineCMacro("alignas", "_Alignas");
    soup_translator.defineCMacro("nullptr", "((void*)0)");
    soup_translator.addIncludePath(b.path("inc"));
    soup_translator.addIncludePath(b.path("src"));
    soup_translator.addIncludePath(b.path("../../../port/posix/inc"));
    soup_translator.addIncludePath(b.path("../../../port/posix/src"));
    soup_translator.addIncludePath(deps.if_lib.getEmittedIncludeTree());
    soup_translator.addIncludePath(deps.io_lib.getEmittedIncludeTree());
    soup_translator.addIncludePath(deps.mem_lib.getEmittedIncludeTree());
    soup_translator.addIncludePath(deps.core_lib.getEmittedIncludeTree());

    const soup_lib_mod = b.createModule(.{
        .root_source_file = b.path("src/soup_root.zig"),
        .target = target,
        .optimize = optimize,
    });
    soup_lib_mod.addImport("c", soup_translator.mod);
    configureCommonModule(b, soup_lib_mod, deps);
    const soup_lib = b.addLibrary(.{
        .name = "alphabet_soup_zig",
        .linkage = .static,
        .root_module = soup_lib_mod,
    });

    const app_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });
    app_mod.addImport("c", soup_translator.mod);
    configureCommonModule(b, app_mod, deps);
    app_mod.linkLibrary(soup_lib);
    const exe = b.addExecutable(.{
        .name = "alphabet_soup",
        .root_module = app_mod,
    });
    exe.link_gc_sections = true;
    b.installArtifact(exe);

    b.step(
        "verify-host-artifact",
        "Check the emitted binary architecture, deployment target, and system linkage",
    ).dependOn(ra8_build.addVerifyHostArtifactStep(b, exe));

    const run_app = b.addRunArtifact(exe);
    run_app.addPassthruArgs();
    b.step("run", "Run the alphabet_soup word-search solver").dependOn(&run_app.step);

    const test_mod = b.createModule(.{
        .root_source_file = b.path("tests/alphabet_soup_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_mod.addImport("c", soup_translator.mod);
    configureCommonModule(b, test_mod, deps);
    test_mod.linkLibrary(soup_lib);
    const unit_tests = b.addTest(.{
        .name = "test_alphabet_soup",
        .root_module = test_mod,
    });
    unit_tests.link_gc_sections = true;

    const test_step = b.step("test", "Run alphabet_soup unit and CLI contract tests");
    const run_unit_tests = b.addRunArtifact(unit_tests);
    run_unit_tests.setCwd(b.path("."));
    ra8_build.configureHostTestRun(b, test_step, unit_tests, run_unit_tests);
    test_step.dependOn(&run_unit_tests.step);

    // Positive CLI contract checks matching the CTest suite.
    {
        const cli_abs = b.addRunArtifact(exe);
        cli_abs.setName("cli sample_5x5");
        cli_abs.addFileArg(b.path("resources/sample_5x5.txt"));
        cli_abs.expectStdOutEqual("HELLO 0:0 4:4\nGOOD 4:0 4:3\nBYE 1:3 1:1\n");
        ra8_build.configureHostTestRun(b, test_step, exe, cli_abs);
        test_step.dependOn(&cli_abs.step);
    }
    {
        const cli_rel = b.addRunArtifact(exe);
        cli_rel.setName("cli sample_3x3");
        cli_rel.setCwd(b.path("resources"));
        cli_rel.addArg("sample_3x3.txt");
        cli_rel.expectStdOutEqual("ABC 0:0 0:2\nAEI 0:0 2:2\n");
        ra8_build.configureHostTestRun(b, test_step, exe, cli_rel);
        test_step.dependOn(&cli_rel.step);
    }

    // Negative CLI contract checks: every invalid input must exit non-zero cleanly.
    {
        const cli_usage = b.addRunArtifact(exe);
        cli_usage.setName("cli usage");
        cli_usage.expectExitCode(1);
        ra8_build.configureHostTestRun(b, test_step, exe, cli_usage);
        test_step.dependOn(&cli_usage.step);
    }
    {
        const cli_empty_path = b.addRunArtifact(exe);
        cli_empty_path.setName("cli empty path");
        cli_empty_path.addArg("");
        cli_empty_path.expectExitCode(1);
        ra8_build.configureHostTestRun(b, test_step, exe, cli_empty_path);
        test_step.dependOn(&cli_empty_path.step);
    }
    {
        const cli_missing = b.addRunArtifact(exe);
        cli_missing.setName("cli missing file");
        cli_missing.addArg("does-not-exist.txt");
        cli_missing.expectExitCode(1);
        ra8_build.configureHostTestRun(b, test_step, exe, cli_missing);
        test_step.dependOn(&cli_missing.step);
    }
    {
        const cli_root = b.addRunArtifact(exe);
        cli_root.setName("cli root directory");
        cli_root.addArg("/");
        cli_root.expectExitCode(1);
        ra8_build.configureHostTestRun(b, test_step, exe, cli_root);
        test_step.dependOn(&cli_root.step);
    }
    {
        const cli_empty_file = b.addRunArtifact(exe);
        cli_empty_file.setName("cli empty file");
        cli_empty_file.addArg("/dev/null");
        cli_empty_file.expectExitCode(1);
        ra8_build.configureHostTestRun(b, test_step, exe, cli_empty_file);
        test_step.dependOn(&cli_empty_file.step);
    }
    {
        const oversize_bytes = b.allocator.alloc(u8, 65535) catch @panic("OOM");
        @memset(oversize_bytes, 'A');
        const oversize_fixture = b.addWriteFiles().add("alphabet_soup_oversize.txt", oversize_bytes);
        const cli_oversize = b.addRunArtifact(exe);
        cli_oversize.setName("cli oversize file");
        cli_oversize.addFileArg(oversize_fixture);
        cli_oversize.expectExitCode(1);
        ra8_build.configureHostTestRun(b, test_step, exe, cli_oversize);
        test_step.dependOn(&cli_oversize.step);
    }
    {
        const cli_malformed = b.addRunArtifact(exe);
        cli_malformed.setName("cli malformed file");
        cli_malformed.addFileArg(b.path("resources/malformed.txt"));
        cli_malformed.expectExitCode(1);
        ra8_build.configureHostTestRun(b, test_step, exe, cli_malformed);
        test_step.dependOn(&cli_malformed.step);
    }
    {
        const long_path = b.allocator.alloc(u8, 512) catch @panic("OOM");
        @memset(long_path, 'a');
        const cli_long_path = b.addRunArtifact(exe);
        cli_long_path.setName("cli long path");
        cli_long_path.addArg(long_path);
        cli_long_path.expectExitCode(1);
        ra8_build.configureHostTestRun(b, test_step, exe, cli_long_path);
        test_step.dependOn(&cli_long_path.step);
    }
    {
        const cli_missing_parent = b.addRunArtifact(exe);
        cli_missing_parent.setName("cli missing parent");
        cli_missing_parent.addArg("/ra8-alphabet-soup-missing/file.txt");
        cli_missing_parent.expectExitCode(1);
        ra8_build.configureHostTestRun(b, test_step, exe, cli_missing_parent);
        test_step.dependOn(&cli_missing_parent.step);
    }
    if (target.result.os.tag == .linux) {
        const cli_read_err = b.addRunArtifact(exe);
        cli_read_err.setName("cli read error");
        cli_read_err.addArg("/proc/self/mem");
        cli_read_err.expectExitCode(1);
        ra8_build.configureHostTestRun(b, test_step, exe, cli_read_err);
        test_step.dependOn(&cli_read_err.step);
    }
}
