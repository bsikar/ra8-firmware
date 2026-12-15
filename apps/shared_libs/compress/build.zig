//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the Zig implementation of the `compress` facade
//! (RA8FW-1155). CMake consumes the installed static library through the
//! unchanged headers in inc/. Template: apps/shared_libs/jof/build.zig.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

fn addMinizZigLibrary(
    b: *std.Build,
    name: []const u8,
    zig_deflate_dep: *std.Build.Dependency,
    mod_name: []const u8,
    target: std.Build.ResolvedTarget,
) *std.Build.Step.Compile {
    const mod = zig_deflate_dep.module(mod_name);
    const lib = b.addLibrary(.{
        .name = name,
        .linkage = .static,
        .root_module = mod,
    });
    lib.bundle_compiler_rt = target.result.os.tag != .freestanding;
    lib.link_function_sections = true;
    lib.link_data_sections = true;
    lib.installHeader(zig_deflate_dep.namedWriteFiles("miniz_headers").getDirectory().path(b, "miniz.h"), "miniz.h");
    return lib;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});
    const ra8_fs_mod = b.dependency("ra8_fs", .{ .target = target, .optimize = optimize }).module("ra8_fs");
    const ra8_io_mod = b.dependency("ra8_io", .{ .target = target, .optimize = optimize }).module("ra8_io");

    const zig_deflate_dep = b.dependency("zig_deflate", .{
        .target = target,
        .optimize = optimize,
    });

    const miniz_include = b.addNamedWriteFiles("miniz_include");
    _ = miniz_include.addCopyFile(zig_deflate_dep.namedWriteFiles("miniz_headers").getDirectory().path(b, "miniz.h"), "miniz.h");

    // First-party Zig miniz C-ABI compatibility archives backed by zig_deflate:
    const miniz_lib = addMinizZigLibrary(b, "miniz", zig_deflate_dep, "miniz_compat_core", target);
    const miniz_archive_lib = addMinizZigLibrary(b, "miniz_archive", zig_deflate_dep, "miniz_compat_archive", target);
    const miniz_host_lib = addMinizZigLibrary(b, "miniz_host", zig_deflate_dep, "miniz_compat_archive", target);
    if (target.result.os.tag != .freestanding) {
        b.installArtifact(miniz_lib);
        b.installArtifact(miniz_archive_lib);
        b.installArtifact(miniz_host_lib);
    }

    const compress_api_mod = b.addModule("compress", .{
        .root_source_file = b.path("src/compress.zig"),
    });

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/ra8_compress_abi.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    const library = b.addLibrary(.{
        .name = "compress",
        .linkage = .static,
        .root_module = library_module,
    });
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    library.installHeader(b.path("inc/ra8_compress.h"), "ra8_compress.h");
    b.installArtifact(library);

    const vfs_module = b.createModule(.{
        .imports = &.{ .{ .name = "ra8_fs", .module = ra8_fs_mod }, .{ .name = "ra8_io", .module = ra8_io_mod }, .{ .name = "compress", .module = compress_api_mod } },
        .root_source_file = b.path("src/ra8_vfs_compress_abi.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    const vfs_library = b.addLibrary(.{
        .name = "vfs_compress",
        .linkage = .static,
        .root_module = vfs_module,
    });
    vfs_library.bundle_compiler_rt = vfs_library.root_module.resolved_target.?.result.os.tag != .freestanding;
    vfs_library.root_module.pic = true;
    vfs_library.installHeader(b.path("inc/ra8_vfs_compress.h"), "ra8_vfs_compress.h");

    b.installArtifact(vfs_library);

    const vfs_test_under = b.createModule(.{
        .imports = &.{ .{ .name = "ra8_fs", .module = ra8_fs_mod }, .{ .name = "ra8_io", .module = ra8_io_mod }, .{ .name = "compress", .module = compress_api_mod } },
        .root_source_file = b.path("src/ra8_vfs_compress_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const vfs_test_module = b.createModule(.{
        .root_source_file = b.path("tests/vfs_compress_abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    vfs_test_module.addImport("vfs_compress", vfs_test_under);
    const vfs_test = b.addTest(.{ .root_module = vfs_test_module });
    const vfs_stub_module = b.createModule(.{
        .root_source_file = b.path("teststub/vfs_compress_test_stubs.zig"),
        .target = target,
        .optimize = optimize,
    });
    const vfs_stub = b.addLibrary(.{
        .name = "vfs_compress_test_stubs",
        .linkage = .static,
        .root_module = vfs_stub_module,
    });
    vfs_test.root_module.linkLibrary(vfs_stub);
    const run_vfs_test = b.addRunArtifact(vfs_test);

    const compress_test_under = b.createModule(.{
        .root_source_file = b.path("src/ra8_compress_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const compress_test_module = b.createModule(.{
        .root_source_file = b.path("tests/compress_abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });

    const miniz_hdr = b.addWriteFiles().add("miniz_probe_c.h",
        \\#define MINIZ_NO_STDIO 1
        \\#define MINIZ_NO_TIME 1
        \\#define MINIZ_NO_ARCHIVE_APIS 1
        \\#define MINIZ_NO_MALLOC 1
        \\#include "miniz.h"
        \\
    );
    const miniz_translator: Translator = .init(b.dependency("translate_c", .{}), .{
        .c_source_file = miniz_hdr,
        .target = target,
        .optimize = optimize,
        .link_libc = target.result.os.tag != .freestanding,
    });
    miniz_translator.addIncludePath(miniz_include.getDirectory());

    compress_test_module.addImport("compress", compress_test_under);
    compress_test_module.addImport("miniz_c", miniz_translator.mod);
    const compress_test = b.addTest(.{ .root_module = compress_test_module });
    if (target.result.os.tag != .freestanding) {
        compress_test.root_module.linkLibrary(miniz_lib);
        compress_test.root_module.link_libc = true;
    }
    const run_compress_test = b.addRunArtifact(compress_test);

    const vfs_test_step = b.step("test", "Run package tests");
    vfs_test_step.dependOn(&run_vfs_test.step);
    vfs_test_step.dependOn(&run_compress_test.step);
    vfs_test_step.dependOn(&miniz_lib.step);
    vfs_test_step.dependOn(&miniz_archive_lib.step);
    vfs_test_step.dependOn(&miniz_host_lib.step);
}
