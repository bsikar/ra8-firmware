//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `rabook_compile`, exporting the Zig RABOOK1 builder /
//! container / raster / XML / pipeline archives (`rabook_compile` and
//! `rabook_compile_no_raster`), the host test fixture helper, and native Zig
//! unit tests.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

fn addMemberObject(
    b: *std.Build,
    name: []const u8,
    source_path: []const u8,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    types_mod: *std.Build.Module,
    build_options: ?*std.Build.Step.Options,
    xml_mod: *std.Build.Module,
    fs_mod: *std.Build.Module,
    imgdec_mod: *std.Build.Module,
    jpeg_mod: *std.Build.Module,
    webp_mod: *std.Build.Module,
) *std.Build.Step.Compile {
    const mod = b.createModule(.{
        .root_source_file = b.path(source_path),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    mod.addImport("rabook_types", types_mod);
    mod.addImport("xml", xml_mod);
    mod.addImport("ra8_fs", fs_mod);
    mod.addImport("ra8_imgdec", imgdec_mod);
    mod.addImport("ra8_jpeg", jpeg_mod);
    mod.addImport("webp", webp_mod);
    if (build_options) |opts| mod.addOptions("rabook_build_options", opts);
    const obj = b.addObject(.{ .name = name, .root_module = mod });
    obj.link_function_sections = true;
    obj.link_data_sections = true;
    return obj;
}

fn configureModule(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    include_raster: bool,
    core_mod: *std.Build.Module,
    xml_mod: *std.Build.Module,
    fs_mod: *std.Build.Module,
    imgdec_mod: *std.Build.Module,
    jpeg_mod: *std.Build.Module,
    webp_mod: *std.Build.Module,
) *std.Build.Module {
    const types_mod = b.createModule(.{
        .root_source_file = b.path("src/rabook_types.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    types_mod.addImport("ra8_core", core_mod);
    types_mod.addImport("ra8_imgdec", imgdec_mod);
    types_mod.addImport("xml", xml_mod);
    const root_mod = b.createModule(.{
        .root_source_file = b.path("src/rabook_compile.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    root_mod.addImport("rabook_types", types_mod);

    const opts = b.addOptions();
    opts.addOption(bool, "no_raster", !include_raster);

    const common_members = [_]struct { name: []const u8, path: []const u8 }{
        .{ .name = "ra8_rabook_finalize", .path = "src/ra8_rabook_finalize.zig" },
        .{ .name = "ra8_rabook_container", .path = "src/ra8_rabook_container.zig" },
        .{ .name = "ra8_rabook_gray4", .path = "src/ra8_rabook_gray4.zig" },
        .{ .name = "ra8_rabook_xml_shim", .path = "src/ra8_rabook_xml_shim.zig" },
        .{ .name = "ra8_rabook_pipeline_fs", .path = "src/ra8_rabook_pipeline_fs.zig" },
    };
    for (common_members) |m| {
        root_mod.addObject(addMemberObject(b, m.name, m.path, target, optimize, types_mod, null, xml_mod, fs_mod, imgdec_mod, jpeg_mod, webp_mod));
    }

    const pipeline_name = if (include_raster) "ra8_rabook_pipeline" else "ra8_rabook_pipeline_no_raster";
    root_mod.addObject(addMemberObject(b, pipeline_name, "src/ra8_rabook_pipeline.zig", target, optimize, types_mod, opts, xml_mod, fs_mod, imgdec_mod, jpeg_mod, webp_mod));

    if (include_raster) {
        root_mod.addObject(addMemberObject(b, "ra8_rabook_raster", "src/ra8_rabook_raster.zig", target, optimize, types_mod, null, xml_mod, fs_mod, imgdec_mod, jpeg_mod, webp_mod));
        root_mod.addObject(addMemberObject(b, "ra8_rabook_comic", "src/ra8_rabook_comic.zig", target, optimize, types_mod, null, xml_mod, fs_mod, imgdec_mod, jpeg_mod, webp_mod));
    }

    return root_mod;
}

fn finalizeArchive(b: *std.Build, lib: *std.Build.Step.Compile) void {
    lib.bundle_compiler_rt = lib.root_module.resolved_target.?.result.os.tag != .freestanding;
    lib.link_function_sections = true;
    lib.link_data_sections = true;
    lib.installHeadersDirectory(b.path("inc"), "", .{});
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const core_artifact = if (target.result.os.tag == .freestanding) "ra8_core" else "ra8_core_zig";
    const core_dep = b.dependency("ra8_core", .{ .target = target, .optimize = optimize });
    const core_lib = core_dep.artifact(core_artifact);
    const core_mod = core_dep.module("ra8_core");
    const xml_mod = b.dependency("ra8_xml", .{ .target = target, .optimize = optimize }).module("xml");
    const fs_mod = b.dependency("ra8_fs", .{ .target = target, .optimize = optimize }).module("ra8_fs");
    const imgdec_mod = b.dependency("ra8_imgdec", .{ .target = target, .optimize = optimize }).module("ra8_imgdec");
    const jpeg_mod = b.dependency("ra8_jpeg", .{ .target = target, .optimize = optimize }).module("ra8_jpeg");
    const webp_mod = b.dependency("webp", .{ .target = target, .optimize = optimize }).module("webp");

    const api_mod = b.addModule("rabook_compile", .{
        .root_source_file = b.path("src/rabook_compile_api.zig"),
    });
    api_mod.addImport("ra8_core", core_mod);
    api_mod.addImport("ra8_imgdec", imgdec_mod);
    api_mod.addImport("xml", xml_mod);
    const book_lib = b.dependency("book", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_book");

    const library = b.addLibrary(.{
        .name = "rabook_compile",
        .linkage = .static,
        .root_module = configureModule(b, target, optimize, true, core_mod, xml_mod, fs_mod, imgdec_mod, jpeg_mod, webp_mod),
    });
    finalizeArchive(b, library);
    const library_no_raster = b.addLibrary(.{
        .name = "rabook_compile_no_raster",
        .linkage = .static,
        .root_module = configureModule(b, target, optimize, false, core_mod, xml_mod, fs_mod, imgdec_mod, jpeg_mod, webp_mod),
    });
    finalizeArchive(b, library_no_raster);
    b.installArtifact(library);
    b.installArtifact(library_no_raster);

    const fix_hdr = b.addWriteFiles().add("rabook_compile_fixture_c.h",
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "ra8_err.h"
        \\#include "rabook_compile.h"
        \\#include "rabook_compile_test_fixture.h"
        \\
    );
    const fix_t: Translator = .init(b.dependency("translate_c", .{}), .{
        .c_source_file = fix_hdr,
        .target = target,
        .optimize = optimize,
        .link_libc = target.result.os.tag != .freestanding,
        .default_init = true,
    });
    if (target.result.os.tag != .freestanding) fix_t.defineCMacro("RA8_OFF_TARGET", "1");
    fix_t.defineCMacro("static_assert", "_Static_assert");
    fix_t.defineCMacro("alignas", "_Alignas");
    fix_t.defineCMacro("alignof", "_Alignof");
    fix_t.defineCMacro("nullptr", "((void*)0)");
    fix_t.addIncludePath(b.path("tests/inc"));
    fix_t.addIncludePath(b.path("inc"));
    fix_t.addIncludePath(core_lib.getEmittedIncludeTree());
    fix_t.addIncludePath(book_lib.getEmittedIncludeTree());
    fix_t.addIncludePath(b.path("../../../tests/support/inc"));

    const fixture_module = b.createModule(.{
        .root_source_file = b.path("tests/rabook_compile_test_fixture.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    if (target.result.os.tag != .freestanding) fixture_module.link_libc = true;
    fixture_module.addImport("c", fix_t.mod);
    const fixture_lib = b.addLibrary(.{
        .name = "rabook_compile_fixture",
        .linkage = .static,
        .root_module = fixture_module,
    });
    fixture_lib.installHeadersDirectory(b.path("tests/inc"), "", .{});

    const parity_fixture_mod = b.createModule(.{
        .root_source_file = b.path("tests/rabook_parity_fixtures.zig"),
        .target = target,
        .optimize = optimize,
    });
    const parity_fixture_lib = b.addLibrary(.{
        .name = "rabook_parity_fixtures",
        .linkage = .static,
        .root_module = parity_fixture_mod,
    });

    if (target.result.os.tag != .freestanding) {
        b.installArtifact(fixture_lib);
        b.installArtifact(parity_fixture_lib);
    }

    const smoke_files = b.addWriteFiles();
    const smoke_c = smoke_files.add("rabook_compile_header_smoke.c",
        \\#include "ra8_rabook_container.h"
        \\#include "rabook_compile.h"
        \\
        \\int ra8_rabook_compile_header_smoke_symbol(void) {
        \\    return (int)sizeof(ra8_rabook_ctx_t);
        \\}
        \\
    );
    const smoke_mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
    });
    if (target.result.os.tag != .freestanding) smoke_mod.link_libc = true;
    smoke_mod.addIncludePath(library.getEmittedIncludeTree());
    smoke_mod.addIncludePath(core_lib.getEmittedIncludeTree());
    smoke_mod.addIncludePath(book_lib.getEmittedIncludeTree());
    smoke_mod.addCSourceFile(.{
        .file = smoke_c,
        .flags = &.{ "-std=gnu23", "-Wall", "-Wextra", "-Werror" },
    });
    const smoke_obj = b.addObject(.{
        .name = "rabook_compile_header_smoke",
        .root_module = smoke_mod,
    });

    const zig_test_mod = b.createModule(.{
        .root_source_file = b.path("tests/rabook_compile_zig_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    const test_types = b.createModule(.{ .root_source_file = b.path("src/rabook_types.zig"), .target = target, .optimize = optimize });
    test_types.addImport("ra8_core", core_mod);
    test_types.addImport("ra8_imgdec", imgdec_mod);
    test_types.addImport("xml", xml_mod);
    const test_compile = b.createModule(.{ .root_source_file = b.path("src/rabook_compile.zig"), .target = target, .optimize = optimize });
    const test_finalize = b.createModule(.{ .root_source_file = b.path("src/ra8_rabook_finalize.zig"), .target = target, .optimize = optimize });
    const test_gray4 = b.createModule(.{ .root_source_file = b.path("src/ra8_rabook_gray4.zig"), .target = target, .optimize = optimize });
    const test_container = b.createModule(.{ .root_source_file = b.path("src/ra8_rabook_container.zig"), .target = target, .optimize = optimize });
    for ([_]*std.Build.Module{ test_compile, test_finalize, test_gray4, test_container }) |m| m.addImport("rabook_types", test_types);
    zig_test_mod.addImport("types", test_types);
    zig_test_mod.addImport("compile", test_compile);
    zig_test_mod.addImport("finalize", test_finalize);
    zig_test_mod.addImport("gray4", test_gray4);
    zig_test_mod.addImport("container", test_container);
    const zig_tests = b.addTest(.{ .root_module = zig_test_mod });

    const test_step = b.step("test", "Run rabook_compile Zig tests and verify public headers");
    test_step.dependOn(&library.step);
    test_step.dependOn(&library_no_raster.step);
    test_step.dependOn(&fixture_lib.step);
    test_step.dependOn(&smoke_obj.step);
    test_step.dependOn(&b.addRunArtifact(zig_tests).step);
}
