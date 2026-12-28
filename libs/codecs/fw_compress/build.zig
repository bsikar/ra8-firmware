//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `fw_compress`: pure-Zig DEFLATE/zlib compression module
//! backed directly by `fw_deflate`, plus thin static library compatibility for
//! `libs/core/ra8_io`.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

fn addDeflateCompatLib(
    b: *std.Build,
    name: []const u8,
    fw_deflate_mod: *std.Build.Module,
    target: std.Build.ResolvedTarget,
) *std.Build.Step.Compile {
    const lib = b.addLibrary(.{
        .name = name,
        .linkage = .static,
        .root_module = fw_deflate_mod,
    });
    lib.bundle_compiler_rt = target.result.os.tag != .freestanding;
    lib.link_function_sections = true;
    lib.link_data_sections = true;
    return lib;
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const fw_deflate_mod = b.dependency("fw_deflate", .{
        .target = target,
        .optimize = optimize,
    }).module("fw_deflate");

    // Empty compatibility archive names retained until build/archives.zig drops miniz refs.
    const miniz_lib = addDeflateCompatLib(b, "miniz", fw_deflate_mod, target);
    const miniz_archive_lib = addDeflateCompatLib(b, "miniz_archive", fw_deflate_mod, target);
    const miniz_host_lib = addDeflateCompatLib(b, "miniz_host", fw_deflate_mod, target);
    if (target.result.os.tag != .freestanding) {
        b.installArtifact(miniz_lib);
        b.installArtifact(miniz_archive_lib);
        b.installArtifact(miniz_host_lib);
    }

    const compress_mod = b.addModule("fw_compress", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
    });
    compress_mod.addImport("fw_deflate", fw_deflate_mod);

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/fw_compress.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    library_module.addImport("fw_deflate", fw_deflate_mod);
    const library = b.addLibrary(.{
        .name = "fw_compress",
        .linkage = .static,
        .root_module = library_module,
    });
    library.bundle_compiler_rt = target.result.os.tag != .freestanding;
    library.root_module.pic = true;
    b.installArtifact(library);

    const test_step = b.step("test", "Run package tests");

    const abi_test_mod = b.createModule(.{
        .root_source_file = b.path("src/fw_compress.zig"),
        .target = target,
        .optimize = optimize,
    });
    abi_test_mod.addImport("fw_deflate", fw_deflate_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = abi_test_mod })).step);

    const zig_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/fw_compress.zig"),
        .target = target,
        .optimize = optimize,
    });
    zig_test_mod.addImport("fw_compress", compress_mod);
    zig_test_mod.addImport("fw_deflate", fw_deflate_mod);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = zig_test_mod })).step);

    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = compress_mod })).step);
}
