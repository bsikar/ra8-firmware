//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `comic`, exporting the Zig-implemented static library and
//! public headers in `inc/`, plus native Zig unit tests.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

const ObjectSpec = struct {
    name: []const u8,
    src: []const u8,
};

const zig_objects = [_]ObjectSpec{
    .{ .name = "comic_core", .src = "src/comic.zig" },
    .{ .name = "comic_cbz", .src = "src/comic_cbz.zig" },
    .{ .name = "comic_cbr", .src = "src/comic_cbr.zig" },
    .{ .name = "comic_cbt", .src = "src/comic_cbt.zig" },
    .{ .name = "comic_wrapped", .src = "src/comic_wrapped.zig" },
    .{ .name = "comic_tiles", .src = "src/comic_tiles.zig" },
    .{ .name = "ra8_rar", .src = "src/ra8_rar.zig" },
    .{ .name = "ra8_rar5", .src = "src/ra8_rar5.zig" },
    .{ .name = "ra8_rar5_tables", .src = "src/ra8_rar5_tables.zig" },
};

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const core_artifact = if (target.result.os.tag == .freestanding) "ra8_core" else "ra8_core_zig";
    const core_lib = b.dependency("ra8_core", .{
        .target = target,
        .optimize = optimize,
    }).artifact(core_artifact);
    const mem_lib = b.dependency("ra8_mem", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_mem");
    const unarch_dep = b.dependency("unarch", .{
        .target = target,
        .optimize = optimize,
    });
    const epub_miniz_lib = b.dependency("epub", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_epub_miniz");
    const jof_lib = b.dependency("jof", .{
        .target = target,
        .optimize = optimize,
    }).artifact("jof");
    const compress_dep = if (target.result.os.tag != .freestanding)
        b.dependency("compress", .{
            .target = target,
            .optimize = optimize,
        })
    else
        null;

    const core_mod = b.dependency("ra8_core", .{ .target = target, .optimize = optimize }).module("ra8_core");
    const mem_mod = b.dependency("ra8_mem", .{ .target = target, .optimize = optimize }).module("ra8_mem");
    const imgdec_mod = b.dependency("ra8_imgdec", .{ .target = target, .optimize = optimize }).module("ra8_imgdec");
    const unarch_mod = unarch_dep.module("unarch");
    const jof_mod = b.dependency("jof", .{ .target = target, .optimize = optimize }).module("jof");

    const types_mod = b.createModule(.{
        .root_source_file = b.path("src/comic_types.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
        .imports = &.{
            .{ .name = "ra8_core", .module = core_mod },
            .{ .name = "ra8_mem", .module = mem_mod },
            .{ .name = "ra8_imgdec", .module = imgdec_mod },
            .{ .name = "unarch", .module = unarch_mod },
            .{ .name = "jof", .module = jof_mod },
        },
    });

    const library_module = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    for (zig_objects) |spec| {
        const obj_mod = b.createModule(.{
            .root_source_file = b.path(spec.src),
            .target = target,
            .optimize = optimize,
            .pic = true,
        });
        obj_mod.addImport("comic_types", types_mod);
        const obj = b.addObject(.{
            .name = spec.name,
            .root_module = obj_mod,
        });
        obj.link_function_sections = true;
        obj.link_data_sections = true;
        library_module.addObject(obj);
    }

    const library = b.addLibrary(.{
        .name = "comic",
        .linkage = .static,
        .root_module = library_module,
    });
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const smoke_files = b.addWriteFiles();
    const smoke_c = smoke_files.add("comic_header_smoke.c",
        \\#include "comic.h"
        \\#include "comic_tiles.h"
        \\
        \\int ra8_comic_header_smoke_symbol(void) {
        \\    return (int)sizeof(comic_page_t);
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
    smoke_mod.addIncludePath(mem_lib.getEmittedIncludeTree());
    smoke_mod.addIncludePath(unarch_dep.artifact("unarch_io").getEmittedIncludeTree());
    smoke_mod.addIncludePath(unarch_dep.artifact("unarch_tar").getEmittedIncludeTree());
    smoke_mod.addIncludePath(unarch_dep.artifact("unarch_gzip").getEmittedIncludeTree());
    smoke_mod.addIncludePath(unarch_dep.artifact("unarch_xz").getEmittedIncludeTree());
    smoke_mod.addIncludePath(epub_miniz_lib.getEmittedIncludeTree());
    smoke_mod.addIncludePath(jof_lib.getEmittedIncludeTree());
    smoke_mod.addCSourceFile(.{
        .file = smoke_c,
        .flags = &.{ "-std=gnu23", "-Wall", "-Wextra", "-Werror" },
    });
    const smoke_obj = b.addObject(.{
        .name = "comic_header_smoke",
        .root_module = smoke_mod,
    });

    const test_step = b.step("test", "Build comic static library, verify headers, and run Zig tests");
    test_step.dependOn(&library.step);
    test_step.dependOn(&smoke_obj.step);

    if (compress_dep) |cdep| {
        const test_mod = b.createModule(.{
            .root_source_file = b.path("tests/comic_zig_test.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        });
        test_mod.addImport("comic_types", types_mod);
        test_mod.linkLibrary(library);
        test_mod.linkLibrary(epub_miniz_lib);
        test_mod.linkLibrary(cdep.artifact("miniz_archive"));
        test_mod.linkLibrary(unarch_dep.artifact("unarch_tar"));
        test_mod.linkLibrary(unarch_dep.artifact("unarch_io"));

        const zig_tests = b.addTest(.{
            .name = "comic_zig_tests",
            .root_module = test_mod,
        });
        const run_zig_tests = b.addRunArtifact(zig_tests);
        test_step.dependOn(&run_zig_tests.step);
    }
}
