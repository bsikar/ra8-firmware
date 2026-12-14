//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! tools/glyph_bench -- pure-Zig host build of the glyph-cache budget sweep.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

const c_header =
    \\#include <stddef.h>
    \\#include <stdint.h>
    \\#include "ra8_attributes.h"
    \\#include "ra8_err.h"
    \\#include "ra8_glyph_atlas.h"
    \\#include "ra8_host.h"
    \\#include "ra8_io_stream.h"
    \\#include "ra8_keycache.h"
    \\#include "ra8_log.h"
    \\
;

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    const optimize = b.standardOptimizeOption(.{ .preferred_optimize_mode = .ReleaseFast });

    const posix_dep = b.dependency("ra8_posix", .{ .target = target, .optimize = optimize });
    const if_dep = b.dependency("ra8_if", .{ .target = target, .optimize = optimize });
    const io_dep = b.dependency("ra8_io", .{ .target = target, .optimize = optimize, .units = "stream" });
    const mem_dep = b.dependency("ra8_mem", .{ .target = target, .optimize = optimize });
    const core_dep = b.dependency("ra8_core", .{ .target = target, .optimize = optimize });
    const arch_dep = b.dependency("ra8_arch", .{ .target = target, .optimize = optimize });

    const posix_lib = posix_dep.artifact("ra8_posix");
    const if_lib = if_dep.artifact("if");
    const io_lib = io_dep.artifact("ra8_io");
    const mem_lib = mem_dep.artifact("ra8_mem");
    const core_c_lib = core_dep.artifact("ra8_core");
    const core_lib = core_dep.artifact("ra8_core_zig");
    const arch_lib = arch_dep.artifact("ra8_arch");

    const hdr = b.addWriteFiles().add("glyph_bench_c.h", c_header);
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
    t.addIncludePath(core_c_lib.getEmittedIncludeTree());
    t.addIncludePath(mem_lib.getEmittedIncludeTree());
    t.addIncludePath(io_lib.getEmittedIncludeTree());
    t.addIncludePath(if_lib.getEmittedIncludeTree());
    t.addIncludePath(b.path("../../port/posix/inc"));
    t.addIncludePath(b.path("../../port/posix/src"));

    const mod = b.createModule(.{
        .root_source_file = b.path("src/glyph_bench.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("c", t.mod);
    mod.linkLibrary(posix_lib);
    mod.linkLibrary(if_lib);
    mod.linkLibrary(io_lib);
    mod.linkLibrary(mem_lib);
    mod.linkLibrary(core_lib);
    mod.linkLibrary(arch_lib);

    const exe = b.addExecutable(.{ .name = "glyph_bench", .root_module = mod });
    exe.link_gc_sections = true;
    b.installArtifact(exe);

    const test_step = b.step("test", "Run the glyph_bench contract tests");
    const test_options = b.addOptions();
    test_options.addOptionPath("tool_exe", exe.getEmittedBin());
    const ztest_mod = b.createModule(.{
        .root_source_file = b.path("tests/glyph_bench_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    ztest_mod.addOptions("tool_options", test_options);
    const ztest = b.addTest(.{ .root_module = ztest_mod });
    const run_ztest = b.addRunArtifact(ztest);
    ra8_build.configureHostTestRun(b, test_step, ztest, run_ztest);
    test_step.dependOn(&run_ztest.step);
}
