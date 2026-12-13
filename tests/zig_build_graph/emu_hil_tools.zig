//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Host unit tests and CLI selftest wiring for tools/ra8_emu_hil (RA8FW-1581).

const std = @import("std");

pub fn addTests(b: *std.Build, zig_test_step: *std.Build.Step, optimize: std.builtin.OptimizeMode) void {
    const lib_mod = b.createModule(.{
        .root_source_file = b.path("tools/ra8_emu_hil/src/root.zig"),
        .target = b.graph.host,
        .optimize = optimize,
    });
    const main_mod = b.createModule(.{
        .root_source_file = b.path("tools/ra8_emu_hil/src/main.zig"),
        .target = b.graph.host,
        .optimize = optimize,
    });
    main_mod.addImport("ra8_emu_hil", lib_mod);
    const exe = b.addExecutable(.{
        .name = "ra8_emu_hil",
        .root_module = main_mod,
    });

    const opts = b.addOptions();
    opts.addOptionPath("tool_exe", exe.getEmittedBin());

    const test_mod = b.createModule(.{
        .root_source_file = b.path("tools/ra8_emu_hil/tests/emu_hil_test.zig"),
        .target = b.graph.host,
        .optimize = optimize,
    });
    test_mod.addImport("ra8_emu_hil", lib_mod);
    test_mod.addOptions("tool_options", opts);

    const tests = b.addTest(.{ .root_module = test_mod });
    const run_tests = b.addRunArtifact(tests);
    run_tests.setCwd(b.path("."));
    zig_test_step.dependOn(&run_tests.step);

    const run_selftest = b.addRunArtifact(exe);
    run_selftest.setCwd(b.path("."));
    run_selftest.addArg("--selftest");
    run_selftest.expectExitCode(0);
    zig_test_step.dependOn(&run_selftest.step);
}
