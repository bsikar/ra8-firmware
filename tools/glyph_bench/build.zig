//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! tools/glyph_bench -- pure-Zig host build of the glyph-cache budget sweep.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    const optimize = b.standardOptimizeOption(.{ .preferred_optimize_mode = .ReleaseFast });

    const posix_dep = b.dependency("ra8_posix", .{ .target = target, .optimize = optimize });
    const if_dep = b.dependency("ra8_if", .{ .target = target, .optimize = optimize });
    const io_dep = b.dependency("ra8_io", .{ .target = target, .optimize = optimize, .units = "stream" });
    const mem_dep = b.dependency("fw_mem", .{ .target = target, .optimize = optimize });
    const core_dep = b.dependency("fw_core", .{ .target = target, .optimize = optimize });
    const arch_dep = b.dependency("fw_arch_armv8m", .{ .target = target, .optimize = optimize });

    const posix_lib = posix_dep.artifact("ra8_posix");
    const if_lib = if_dep.artifact("if");
    const io_lib = io_dep.artifact("ra8_io");
    const mem_lib = mem_dep.artifact("fw_mem");
    const core_lib = core_dep.artifact("fw_core_zig");
    const arch_lib = arch_dep.artifact("fw_arch_armv8m");

    const mod = b.createModule(.{
        .root_source_file = b.path("src/glyph_bench.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    mod.addImport("fw_core", core_dep.module("fw_core"));
    mod.addImport("fw_mem", mem_dep.module("fw_mem"));
    mod.addImport("ra8_posix", posix_dep.module("ra8_posix"));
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
    const glyph_inline_test = b.addTest(.{ .root_module = mod });
    const run_glyph_inline = b.addRunArtifact(glyph_inline_test);
    ra8_build.configureHostTestRun(b, test_step, glyph_inline_test, run_glyph_inline);
    test_step.dependOn(&run_glyph_inline.step);
}
