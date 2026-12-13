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

    b.step(
        "verify-host-artifact",
        "Check the emitted jof-worker architecture, deployment target, and system linkage",
    ).dependOn(ra8_build.addVerifyHostArtifactStep(b, worker));

    const test_step = b.step("test", "Run cbz2jof worker and Go test suites");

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

    const go_exe = b.findProgram(.{ .names = &.{"go"} });
    if (go_exe) |go| {
        const go_build = b.addSystemCommand(&.{ go, "build", "-trimpath", "-o" });
        const cbz2jof_bin = go_build.addOutputFileArg("cbz2jof");
        go_build.addArg("./cmd/cbz2jof");
        go_build.setCwd(b.path("go"));
        go_build.addFileInput(b.path("go/go.mod"));
        go_build.addFileInput(b.path("go/cbz2jof.go"));
        go_build.addFileInput(b.path("go/cmd/cbz2jof/main.go"));

        const install_cli = b.addInstallBinFile(cbz2jof_bin, "cbz2jof");
        b.getInstallStep().dependOn(&install_cli.step);

        const run_cli = b.addSystemCommand(&.{
            "sh",
            "-c",
            "worker=\"$(cd \"$(dirname \"$1\")\" && pwd)/$(basename \"$1\")\"; cli=\"$2\"; shift 2; CBZ2JOF_WORKER=\"$worker\" exec \"$cli\" \"$@\"",
            "_",
        });
        run_cli.setName("run cbz2jof");
        run_cli.addArtifactArg(worker);
        run_cli.addFileArg(cbz2jof_bin);
        run_cli.addPassthruArgs();
        run_cli.step.dependOn(&install_cli.step);
        b.step("run", "Run the cbz2jof CLI").dependOn(&run_cli.step);

        const go_unit = b.addSystemCommand(&.{ go, "test", "./..." });
        go_unit.setName("cbz2jof go unit tests");
        go_unit.setCwd(b.path("go"));
        go_unit.has_side_effects = true;
        test_step.dependOn(&go_unit.step);

        const go_realworker = b.addSystemCommand(&.{
            "sh",
            "-c",
            "worker=\"$(cd \"$(dirname \"$1\")\" && pwd)/$(basename \"$1\")\"; shift; CBZ2JOF_WORKER=\"$worker\" exec \"$@\"",
            "_",
        });
        go_realworker.setName("cbz2jof go realworker tests");
        go_realworker.addArtifactArg(worker);
        go_realworker.addArgs(&.{ go, "test", "-tags", "realworker", "./tests/" });
        go_realworker.setCwd(b.path("go"));
        go_realworker.has_side_effects = true;
        test_step.dependOn(&go_realworker.step);
    } else {
        const run_worker = b.addRunArtifact(worker);
        run_worker.addPassthruArgs();
        b.step("run", "Run the jof-worker binary").dependOn(&run_worker.step);
    }
}
