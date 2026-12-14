//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! mkfontimg -- pure-Zig FAT16 SD-card image builder for font files.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

const c_header =
    \\#include <errno.h>
    \\#include <fcntl.h>
    \\#include <limits.h>
    \\#include <stddef.h>
    \\#include <stdint.h>
    \\#include <stdio.h>
    \\#include <string.h>
    \\#include <sys/stat.h>
    \\#include <sys/types.h>
    \\#include <unistd.h>
    \\#include "ra8_attributes.h"
    \\#include "ra8_err.h"
    \\#include "ra8_fs.h"
    \\#include "mkfontimg_internal.h"
    \\
;

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    const optimize = b.standardOptimizeOption(.{});

    const core_lib = b.dependency("ra8_core", .{ .target = target, .optimize = optimize }).artifact("ra8_core");
    const fs_lib = b.dependency("ra8_fs", .{ .target = target, .optimize = optimize }).artifact("ra8_fs");

    const hdr = b.addWriteFiles().add("mkfontimg_c.h", c_header);
    const t: Translator = .init(b.dependency("translate_c", .{}), .{
        .c_source_file = hdr,
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .default_init = true,
    });
    t.defineCMacro("RA8_OFF_TARGET", "1");
    t.defineCMacro("static_assert", "_Static_assert");
    t.defineCMacro("alignas", "_Alignas");
    t.defineCMacro("alignof", "_Alignof");
    t.defineCMacro("nullptr", "((void*)0)");
    t.addIncludePath(core_lib.getEmittedIncludeTree());
    t.addIncludePath(fs_lib.getEmittedIncludeTree());
    t.addIncludePath(b.path("inc"));

    const mod = b.createModule(.{
        .root_source_file = b.path("src/mkfontimg.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("c", t.mod);
    mod.linkLibrary(fs_lib);

    const exe = b.addExecutable(.{ .name = "mkfontimg", .root_module = mod });
    b.installArtifact(exe);

    const integration = b.addSystemCommand(&.{ "bash", "tests/integration.sh" });
    integration.setCwd(b.path("."));
    integration.addArtifactArg(exe);
    integration.expectExitCode(0);
    const test_step = b.step("test", "Run the mkfontimg integration suite");
    test_step.dependOn(&integration.step);

    const test_options = b.addOptions();
    test_options.addOptionPath("tool_exe", exe.getEmittedBin());
    const ztest_mod = b.createModule(.{
        .root_source_file = b.path("tests/mkfontimg_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    ztest_mod.addOptions("tool_options", test_options);
    const ztest = b.addTest(.{ .root_module = ztest_mod });
    const run_ztest = b.addRunArtifact(ztest);
    ra8_build.configureHostTestRun(b, test_step, ztest, run_ztest);
    test_step.dependOn(&run_ztest.step);
}
