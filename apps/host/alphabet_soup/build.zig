//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone pure-Zig build and test graph for the alphabet_soup host CLI.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

const Deps = struct {
    posix_mod: *std.Build.Module,
    posix_lib: *std.Build.Step.Compile,
    if_lib: *std.Build.Step.Compile,
    io_lib: *std.Build.Step.Compile,
    mem_lib: *std.Build.Step.Compile,
    core_lib: *std.Build.Step.Compile,
    arch_lib: *std.Build.Step.Compile,
};

fn configureCommonModule(mod: *std.Build.Module, deps: Deps) void {
    mod.link_libc = true;
    mod.addImport("ra8_posix", deps.posix_mod);
    mod.linkLibrary(deps.posix_lib);
    mod.linkLibrary(deps.if_lib);
    mod.linkLibrary(deps.io_lib);
    mod.linkLibrary(deps.mem_lib);
    mod.linkLibrary(deps.core_lib);
    mod.linkLibrary(deps.arch_lib);
}

fn addNegativeCliChecks(
    b: *std.Build,
    exe: *std.Build.Step.Compile,
    test_step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
) void {
    const cases = [_]struct { name: []const u8, arg: ?[]const u8 }{
        .{ .name = "cli usage", .arg = null },
        .{ .name = "cli empty path", .arg = "" },
        .{ .name = "cli missing file", .arg = "does-not-exist.txt" },
        .{ .name = "cli root directory", .arg = "/" },
        .{ .name = "cli empty file", .arg = "/dev/null" },
        .{ .name = "cli missing parent", .arg = "/ra8-alphabet-soup-missing/file.txt" },
    };
    for (cases) |tc| {
        const run = b.addRunArtifact(exe);
        run.setName(tc.name);
        if (tc.arg) |a| run.addArg(a);
        run.expectExitCode(1);
        ra8_build.configureHostTestRun(b, test_step, exe, run);
        test_step.dependOn(&run.step);
    }

    const oversize_bytes = b.allocator.alloc(u8, 65535) catch @panic("OOM");
    @memset(oversize_bytes, 'A');
    const oversize_fixture = b.addWriteFiles().add("alphabet_soup_oversize.txt", oversize_bytes);
    const cli_oversize = b.addRunArtifact(exe);
    cli_oversize.setName("cli oversize file");
    cli_oversize.addFileArg(oversize_fixture);
    cli_oversize.expectExitCode(1);
    ra8_build.configureHostTestRun(b, test_step, exe, cli_oversize);
    test_step.dependOn(&cli_oversize.step);

    const cli_malformed = b.addRunArtifact(exe);
    cli_malformed.setName("cli malformed file");
    cli_malformed.addFileArg(b.path("resources/malformed.txt"));
    cli_malformed.expectExitCode(1);
    ra8_build.configureHostTestRun(b, test_step, exe, cli_malformed);
    test_step.dependOn(&cli_malformed.step);

    const long_path = b.allocator.alloc(u8, 512) catch @panic("OOM");
    @memset(long_path, 'a');
    const cli_long_path = b.addRunArtifact(exe);
    cli_long_path.setName("cli long path");
    cli_long_path.addArg(long_path);
    cli_long_path.expectExitCode(1);
    ra8_build.configureHostTestRun(b, test_step, exe, cli_long_path);
    test_step.dependOn(&cli_long_path.step);

    if (target.result.os.tag == .linux) {
        const cli_read_err = b.addRunArtifact(exe);
        cli_read_err.setName("cli read error");
        cli_read_err.addArg("/proc/self/mem");
        cli_read_err.expectExitCode(1);
        ra8_build.configureHostTestRun(b, test_step, exe, cli_read_err);
        test_step.dependOn(&cli_read_err.step);
    }
}

fn addPositiveCliChecks(
    b: *std.Build,
    unit_tests: *std.Build.Step.Compile,
    exe: *std.Build.Step.Compile,
    test_step: *std.Build.Step,
) void {
    const run_unit_tests = b.addRunArtifact(unit_tests);
    run_unit_tests.setCwd(b.path("."));
    ra8_build.configureHostTestRun(b, test_step, unit_tests, run_unit_tests);
    test_step.dependOn(&run_unit_tests.step);

    const cli_abs = b.addRunArtifact(exe);
    cli_abs.setName("cli sample_5x5");
    cli_abs.addFileArg(b.path("resources/sample_5x5.txt"));
    cli_abs.expectStdOutEqual("HELLO 0:0 4:4\nGOOD 4:0 4:3\nBYE 1:3 1:1\n");
    ra8_build.configureHostTestRun(b, test_step, exe, cli_abs);
    test_step.dependOn(&cli_abs.step);

    const cli_rel = b.addRunArtifact(exe);
    cli_rel.setName("cli sample_3x3");
    cli_rel.setCwd(b.path("resources"));
    cli_rel.addArg("sample_3x3.txt");
    cli_rel.expectStdOutEqual("ABC 0:0 0:2\nAEI 0:0 2:2\n");
    ra8_build.configureHostTestRun(b, test_step, exe, cli_rel);
    test_step.dependOn(&cli_rel.step);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const posix_dep = b.dependency("ra8_posix", .{ .target = target, .optimize = optimize });
    const deps = Deps{
        .posix_mod = posix_dep.module("ra8_posix"),
        .posix_lib = posix_dep.artifact("ra8_posix"),
        .if_lib = b.dependency("ra8_if", .{ .target = target, .optimize = optimize }).artifact("if"),
        .io_lib = b.dependency("ra8_io", .{ .target = target, .optimize = optimize, .units = "stream" }).artifact("ra8_io"),
        .mem_lib = b.dependency("fw_mem", .{ .target = target, .optimize = optimize }).artifact("fw_mem"),
        .core_lib = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).artifact("fw_core_zig"),
        .arch_lib = b.dependency("fw_arch_armv8m", .{ .target = target, .optimize = optimize }).artifact("fw_arch_armv8m"),
    };

    const soup_lib_mod = b.createModule(.{
        .root_source_file = b.path("src/soup_root.zig"),
        .target = target,
        .optimize = optimize,
    });
    configureCommonModule(soup_lib_mod, deps);

    const app_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });
    app_mod.addImport("soup", soup_lib_mod);
    configureCommonModule(app_mod, deps);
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
    test_mod.addImport("soup", soup_lib_mod);
    configureCommonModule(test_mod, deps);
    const unit_tests = b.addTest(.{
        .name = "test_alphabet_soup",
        .root_module = test_mod,
    });
    unit_tests.link_gc_sections = true;

    const test_step = b.step("test", "Run alphabet_soup unit and CLI contract tests");
    addPositiveCliChecks(b, unit_tests, exe, test_step);
    addNegativeCliChecks(b, exe, test_step, target);
}
