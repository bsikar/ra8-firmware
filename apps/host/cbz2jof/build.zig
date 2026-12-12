//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Standalone Zig build and test graph for cbz2jof and its C jof-worker binary.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

const first_party_flags = [_][]const u8{
    "-std=gnu23",
    "-Wall",
    "-Wextra",
    "-Werror",
    "-DRA8_OFF_TARGET",
};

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
    const core_lib = b.dependency("ra8_core", .{ .target = target, .optimize = optimize }).artifact("ra8_core_zig");
    const arch_lib = b.dependency("ra8_arch", .{ .target = target, .optimize = optimize }).artifact("ra8_arch");

    const worker_mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    worker_mod.link_libc = true;
    worker_mod.addIncludePath(b.path("inc"));
    worker_mod.linkLibrary(webp_dep.artifact("webp"));
    worker_mod.linkLibrary(webp_dep.artifact("webp_vendor"));
    worker_mod.linkLibrary(imgdec_lib);
    worker_mod.linkLibrary(jof_lib);
    worker_mod.linkLibrary(jpeg_lib);
    worker_mod.linkLibrary(compress_dep.artifact("compress"));
    worker_mod.linkLibrary(compress_dep.artifact("miniz"));
    worker_mod.linkLibrary(mem_lib);
    worker_mod.linkLibrary(core_lib);
    worker_mod.linkLibrary(arch_lib);
    worker_mod.addCSourceFiles(.{
        .root = b.path("src"),
        .files = &.{
            "jof_worker.c",
            "jof_worker_main.c",
        },
        .flags = &first_party_flags,
    });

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
