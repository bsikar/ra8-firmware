//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for the Zig implementation of `jof`.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

const JofImports = struct {
    core: *std.Build.Module,
    compress: *std.Build.Module,
    imgdec: *std.Build.Module,
    jpeg: *std.Build.Module,
    webp: *std.Build.Module,
};

fn wireJofImports(mod: *std.Build.Module, imps: JofImports) void {
    mod.addImport("fw_core", imps.core);
    mod.addImport("fw_compress", imps.compress);
    mod.addImport("fw_imgdec", imps.imgdec);
    mod.addImport("fw_jpeg", imps.jpeg);
    mod.addImport("fw_webp", imps.webp);
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const core_mod = b.dependency("fw_core", .{ .target = target, .optimize = optimize }).module("fw_core");
    const compress_mod = b.dependency("fw_compress", .{ .target = target, .optimize = optimize }).module("fw_compress");
    const imgdec_mod = b.dependency("fw_imgdec", .{ .target = target, .optimize = optimize }).module("fw_imgdec");
    const jpeg_mod = b.dependency("fw_jpeg", .{ .target = target, .optimize = optimize }).module("fw_jpeg");
    const webp_mod = b.dependency("fw_webp", .{ .target = target, .optimize = optimize }).module("fw_webp");
    const imps = JofImports{
        .core = core_mod,
        .compress = compress_mod,
        .imgdec = imgdec_mod,
        .jpeg = jpeg_mod,
        .webp = webp_mod,
    };

    const jof_mod = b.addModule("fw_jof", .{
        .root_source_file = b.path("src/jof.zig"),
        .target = target,
        .optimize = optimize,
    });
    jof_mod.addImport("fw_core", core_mod);

    const library_module = b.createModule(.{
        .root_source_file = b.path("src/jof_abi.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    wireJofImports(library_module, imps);
    const library = b.addLibrary(.{
        .name = "fw_jof",
        .linkage = .static,
        .root_module = library_module,
    });
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const sut_module = b.createModule(.{
        .root_source_file = b.path("src/jof_abi.zig"),
        .target = target,
        .optimize = optimize,
    });
    wireJofImports(sut_module, imps);

    const test_module = b.createModule(.{
        .root_source_file = b.path("tests/jof_abi_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    test_module.addImport("jof_abi", sut_module);
    const test_step = b.step("test", "Run Zig jof tests");
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = test_module })).step);
}
