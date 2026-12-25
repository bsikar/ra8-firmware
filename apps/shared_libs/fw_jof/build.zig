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
        .root_source_file = b.path("src/jof_root.zig"),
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
    b.installArtifact(library);

    const sut_module = b.createModule(.{
        .root_source_file = b.path("src/jof_root.zig"),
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

    const types_only_mod = b.createModule(.{
        .root_source_file = b.path("src/jof_types.zig"),
        .target = target,
        .optimize = optimize,
    });
    types_only_mod.addImport("fw_core", core_mod);
    const stubs_wf = b.addWriteFiles();
    const jof_abi_types_src = stubs_wf.add("jof_abi_types.zig", "pub const types = @import(\"jof_types\");\n");
    const jof_abi_types_mod = b.createModule(.{
        .root_source_file = jof_abi_types_src,
        .target = target,
        .optimize = optimize,
    });
    jof_abi_types_mod.addImport("jof_types", types_only_mod);
    const stubs_mod = b.createModule(.{
        .root_source_file = b.path("tests/abi_stubs.zig"),
        .target = target,
        .optimize = optimize,
    });
    stubs_mod.addImport("jof_abi", jof_abi_types_mod);
    const stubs_entry = stubs_wf.add("jof_inline_stubs_entry.zig", "comptime { _ = @import(\"abi_stubs\").Exports; }\n");
    const stubs_entry_mod = b.createModule(.{
        .root_source_file = stubs_entry,
        .target = target,
        .optimize = optimize,
    });
    stubs_entry_mod.addImport("abi_stubs", stubs_mod);
    const stubs_obj = b.addObject(.{
        .name = "jof_inline_test_stubs",
        .root_module = stubs_entry_mod,
    });
    const inline_mod = b.createModule(.{
        .root_source_file = b.path("src/jof_root.zig"),
        .target = target,
        .optimize = optimize,
    });
    wireJofImports(inline_mod, imps);
    inline_mod.addObject(stubs_obj);
    test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = inline_mod })).step);
}
