//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the Zig implementation of the `compress` facade
//! (RA8FW-1155). Consumers consume either the `fw_compress` Zig module or the
//! installed static library through inc/fw_compress.h.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

fn addMinizZigLibrary(
    b: *std.Build,
    name: []const u8,
    fw_deflate_dep: *std.Build.Dependency,
    mod_name: []const u8,
    target: std.Build.ResolvedTarget,
) *std.Build.Step.Compile {
    const mod = fw_deflate_dep.module(mod_name);
    const lib = b.addLibrary(.{
        .name = name,
        .linkage = .static,
        .root_module = mod,
    });
    lib.bundle_compiler_rt = target.result.os.tag != .freestanding;
    lib.link_function_sections = true;
    lib.link_data_sections = true;
    lib.installHeader(fw_deflate_dep.namedWriteFiles("miniz_headers").getDirectory().path(b, "miniz.h"), "miniz.h");
    return lib;
}

fn addPackageTests(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
    fw_deflate_mod: *std.Build.Module,
    miniz_lib: *std.Build.Step.Compile,
) *std.Build.Step {
    const test_step = b.step("test", "Run package tests");
    const sut_abi = b.createModule(.{
        .root_source_file = b.path("src/fw_compress_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    const abi_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/compress_abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_mod.addImport("fw_compress", sut_abi);
    const abi_test = b.addTest(.{ .root_module = abi_test_mod });

    const sut_zig = b.createModule(.{
        .root_source_file = b.path("src/compress.zig"),
        .target = target,
        .optimize = optimize,
    });
    const zig_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/fw_compress_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    zig_test_mod.addImport("fw_compress", sut_zig);
    zig_test_mod.addImport("fw_deflate", fw_deflate_mod);
    const zig_test = b.addTest(.{ .root_module = zig_test_mod });

    if (target.result.os.tag != .freestanding) {
        abi_test.root_module.linkLibrary(miniz_lib);
        abi_test.root_module.link_libc = true;
        zig_test.root_module.linkLibrary(miniz_lib);
        zig_test.root_module.link_libc = true;
    }
    test_step.dependOn(&b.addRunArtifact(abi_test).step);
    test_step.dependOn(&b.addRunArtifact(zig_test).step);
    return test_step;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const fw_deflate_dep = b.dependency("fw_deflate", .{
        .target = target,
        .optimize = optimize,
    });
    const fw_deflate_mod = fw_deflate_dep.module("fw_deflate");

    const miniz_include = b.addNamedWriteFiles("miniz_include");
    _ = miniz_include.addCopyFile(fw_deflate_dep.namedWriteFiles("miniz_headers").getDirectory().path(b, "miniz.h"), "miniz.h");

    // First-party Zig miniz C-ABI compatibility archives backed by fw_deflate:
    const miniz_lib = addMinizZigLibrary(b, "miniz", fw_deflate_dep, "miniz_compat_core", target);
    const miniz_archive_lib = addMinizZigLibrary(b, "miniz_archive", fw_deflate_dep, "miniz_compat_archive", target);
    const miniz_host_lib = addMinizZigLibrary(b, "miniz_host", fw_deflate_dep, "miniz_compat_archive", target);
    if (target.result.os.tag != .freestanding) {
        b.installArtifact(miniz_lib);
        b.installArtifact(miniz_archive_lib);
        b.installArtifact(miniz_host_lib);
    }

    _ = b.addModule("fw_compress", .{
        .root_source_file = b.path("src/compress.zig"),
    });

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/fw_compress_abi.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    const library = b.addLibrary(.{
        .name = "fw_compress",
        .linkage = .static,
        .root_module = library_module,
    });
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    library.installHeader(b.path("inc/fw_compress.h"), "fw_compress.h");
    b.installArtifact(library);

    const test_step = addPackageTests(b, target, optimize, fw_deflate_mod, miniz_lib);
    test_step.dependOn(&miniz_lib.step);
    test_step.dependOn(&miniz_archive_lib.step);
    test_step.dependOn(&miniz_host_lib.step);
}
