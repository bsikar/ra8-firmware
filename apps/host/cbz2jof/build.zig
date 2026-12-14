//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Pure-Zig build and test graph for cbz2jof and its jof-worker binary.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

const worker_c_header =
    \\#include <stddef.h>
    \\#include <stdint.h>
    \\#include "ra8_err.h"
    \\#include "ra8_imgdec.h"
    \\#include "jof_produce.h"
    \\
;

fn translateWorkerHeaders(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    core_inc: std.Build.LazyPath,
    mem_inc: std.Build.LazyPath,
    imgdec_inc: std.Build.LazyPath,
    jof_inc: std.Build.LazyPath,
) *std.Build.Module {
    const header = b.addWriteFiles().add("jof_worker_c.h", worker_c_header);
    const translator: Translator = .init(b.dependency("translate_c", .{}), .{
        .c_source_file = header,
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    translator.addIncludePath(core_inc);
    translator.addIncludePath(mem_inc);
    translator.addIncludePath(imgdec_inc);
    translator.addIncludePath(jof_inc);
    return translator.mod;
}

fn configureWorkerDeps(
    mod: *std.Build.Module,
    worker_c: *std.Build.Module,
    webp_dep: *std.Build.Dependency,
    compress_dep: *std.Build.Dependency,
    imgdec_lib: *std.Build.Step.Compile,
    jof_lib: *std.Build.Step.Compile,
    jpeg_lib: *std.Build.Step.Compile,
    mem_lib: *std.Build.Step.Compile,
    core_lib: *std.Build.Step.Compile,
    arch_lib: *std.Build.Step.Compile,
) void {
    mod.link_libc = true;
    mod.addImport("worker_c", worker_c);
    mod.linkLibrary(webp_dep.artifact("webp"));
    mod.linkLibrary(webp_dep.artifact("webp_vendor"));
    mod.linkLibrary(imgdec_lib);
    mod.linkLibrary(jof_lib);
    mod.linkLibrary(jpeg_lib);
    mod.linkLibrary(compress_dep.artifact("compress"));
    mod.linkLibrary(compress_dep.artifact("miniz"));
    mod.linkLibrary(mem_lib);
    mod.linkLibrary(core_lib);
    mod.linkLibrary(arch_lib);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const webp_dep = b.dependency("webp", .{ .target = target, .optimize = optimize });
    const compress_dep = b.dependency("compress", .{ .target = target, .optimize = optimize });
    const imgdec_lib = b.dependency("ra8_imgdec", .{ .target = target, .optimize = optimize }).artifact("ra8_imgdec");
    const jof_lib = b.dependency("jof", .{ .target = target, .optimize = optimize }).artifact("jof");
    const jpeg_lib = b.dependency("ra8_jpeg", .{ .target = target, .optimize = optimize }).artifact("ra8_jpeg");
    const mem_lib = b.dependency("ra8_mem", .{ .target = target, .optimize = optimize }).artifact("ra8_mem");
    const core_dep = b.dependency("ra8_core", .{ .target = target, .optimize = optimize });
    const core_c_lib = core_dep.artifact("ra8_core");
    const core_lib = core_dep.artifact("ra8_core_zig");
    const arch_lib = b.dependency("ra8_arch", .{ .target = target, .optimize = optimize }).artifact("ra8_arch");

    const worker_c = translateWorkerHeaders(
        b,
        target,
        optimize,
        core_c_lib.getEmittedIncludeTree(),
        mem_lib.getEmittedIncludeTree(),
        imgdec_lib.getEmittedIncludeTree(),
        jof_lib.getEmittedIncludeTree(),
    );

    const worker_mod = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
    });
    configureWorkerDeps(worker_mod, worker_c, webp_dep, compress_dep, imgdec_lib, jof_lib, jpeg_lib, mem_lib, core_lib, arch_lib);

    const worker = b.addExecutable(.{
        .name = "jof-worker",
        .root_module = worker_mod,
    });
    b.installArtifact(worker);

    const cli_mod = b.createModule(.{
        .root_source_file = b.path("src/cbz2jof_main.zig"),
        .target = target,
        .optimize = optimize,
    });
    const cli = b.addExecutable(.{
        .name = "cbz2jof",
        .root_module = cli_mod,
    });
    b.installArtifact(cli);

    const verify_step = b.step(
        "verify-host-artifact",
        "Check the emitted jof-worker and cbz2jof architecture, deployment target, and system linkage",
    );
    verify_step.dependOn(ra8_build.addVerifyHostArtifactStep(b, worker));
    verify_step.dependOn(ra8_build.addVerifyHostArtifactStep(b, cli));

    const run_cli = b.addRunArtifact(cli);
    run_cli.step.dependOn(b.getInstallStep());
    run_cli.addPassthruArgs();
    b.step("run", "Run the cbz2jof CLI").dependOn(&run_cli.step);

    const test_step = b.step("test", "Run cbz2jof worker and CLI test suites");

    const jw_mod = b.createModule(.{
        .root_source_file = b.path("src/jof_worker.zig"),
        .target = target,
        .optimize = optimize,
    });
    configureWorkerDeps(jw_mod, worker_c, webp_dep, compress_dep, imgdec_lib, jof_lib, jpeg_lib, mem_lib, core_lib, arch_lib);
    const worker_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/worker_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    worker_test_mod.addImport("jof_worker", jw_mod);
    configureWorkerDeps(worker_test_mod, worker_c, webp_dep, compress_dep, imgdec_lib, jof_lib, jpeg_lib, mem_lib, core_lib, arch_lib);
    const worker_test = b.addTest(.{ .root_module = worker_test_mod });
    const run_worker_test = b.addRunArtifact(worker_test);
    ra8_build.configureHostTestRun(b, test_step, worker_test, run_worker_test);
    test_step.dependOn(&run_worker_test.step);

    const worker_usage = b.addRunArtifact(worker);
    worker_usage.setName("jof-worker usage");
    worker_usage.expectExitCode(1);
    ra8_build.configureHostTestRun(b, test_step, worker, worker_usage);
    test_step.dependOn(&worker_usage.step);

    const cbz2jof_mod = b.createModule(.{
        .root_source_file = b.path("src/cbz2jof.zig"),
        .target = target,
        .optimize = optimize,
    });
    const test_options = b.addOptions();
    test_options.addOptionPath("worker_exe", worker.getEmittedBin());

    const cbz2jof_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/cbz2jof_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    cbz2jof_test_mod.addImport("cbz2jof", cbz2jof_mod);
    cbz2jof_test_mod.addOptions("tool_options", test_options);
    const cbz2jof_test = b.addTest(.{ .root_module = cbz2jof_test_mod });
    const run_cbz2jof_test = b.addRunArtifact(cbz2jof_test);
    ra8_build.configureHostTestRun(b, test_step, cbz2jof_test, run_cbz2jof_test);
    test_step.dependOn(&run_cbz2jof_test.step);
}
