//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    const optimize = b.standardOptimizeOption(.{});

    const abi_types = b.createModule(.{
        .root_source_file = b.path("src/abi_types.zig"),
        .target = target,
        .optimize = optimize,
    });
    const io_types = b.createModule(.{
        .root_source_file = b.path("../src/io_types.zig"),
        .target = target,
        .optimize = optimize,
    });

    const adapter = b.createModule(.{
        .root_source_file = b.path("src/adapter.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    adapter.addImport("abi_types", abi_types);
    const library = b.addLibrary(.{
        .name = "firmware_pipeline_zig",
        .linkage = .static,
        .root_module = adapter,
    });
    library.bundle_compiler_rt = true;
    const install_library = b.addInstallArtifact(library, .{});
    b.getInstallStep().dependOn(&install_library.step);
    b.step("library", "Build and install the pure Zig ABI library").dependOn(&install_library.step);

    const executable_module = b.createModule(.{
        .root_source_file = b.path("src/main.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    executable_module.addImport("abi_types", abi_types);
    executable_module.addImport("io_types", io_types);
    const executable = b.addExecutable(.{
        .name = "firmware_pipeline_zig_main",
        .root_module = executable_module,
    });
    executable.root_module.addObjectFile(library.getEmittedBin());

    const c_mod = b.createModule(.{
        .root_source_file = b.path("../src/c_support_root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    c_mod.link_libc = true;
    const c_lib = b.addLibrary(.{
        .name = "firmware_pipeline_c",
        .linkage = .static,
        .root_module = c_mod,
    });
    executable.root_module.linkLibrary(c_lib);

    const install_executable = b.addInstallArtifact(executable, .{});
    b.getInstallStep().dependOn(&install_executable.step);
    b.step("executable", "Build and install the Zig-main executable").dependOn(&install_executable.step);

    const test_module = b.createModule(.{
        .root_source_file = b.path("tests/native.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    test_module.addImport("adapter", adapter);
    const tests = b.addTest(.{ .root_module = test_module });
    const test_step = b.step("test", "Run native Zig firmware_pipeline tests");
    const run_tests = b.addRunArtifact(tests);
    ra8_build.configureHostTestRun(b, test_step, tests, run_tests);
    test_step.dependOn(&run_tests.step);
}
