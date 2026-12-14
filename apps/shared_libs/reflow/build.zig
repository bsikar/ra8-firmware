//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Build graph for `apps/shared_libs/reflow`, exporting:
//! - `ra8_reflow_parse`: default v1 reflow archive (preserves pinned v1 HIL CRCs),
//!   or zig_layout v2 when `-Dreflow-v2-engine=true`.
//! - `ra8_reflow_v2`: zig_layout-backed v2 reflow archive (RA8FW-1624).
//! - `zig_layout`: re-exported freestanding layout engine module.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{
        .default_target = ra8_build.hostDefaultTargetQuery(b),
    });
    const optimize = b.standardOptimizeOption(.{});

    const zig_layout_dep = b.dependency("zig_layout", .{
        .target = target,
        .optimize = optimize,
    });
    const zig_layout_mod = zig_layout_dep.module("zig_layout");
    _ = b.addModule("zig_layout", .{
        .root_source_file = zig_layout_dep.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });

    const reflow_v2_engine = b.option(
        bool,
        "reflow-v2-engine",
        "Use the zig_layout v2 engine as the core reflow ABI",
    ) orelse false;

    const core_lib = b.dependency("ra8_core", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_core");
    const mem_lib = b.dependency("ra8_mem", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_mem");
    const imgdec_dep = b.dependency("ra8_imgdec", .{
        .target = target,
        .optimize = optimize,
    });
    const imgdec_lib = imgdec_dep.artifact("ra8_imgdec");
    const gfx_lib = b.dependency("ra8_gfx", .{
        .target = target,
        .optimize = optimize,
    }).artifact("ra8_gfx");
    const webp_lib = b.dependency("webp", .{
        .target = target,
        .optimize = optimize,
    }).artifact("webp");

    const build_options = b.addOptions();
    build_options.addOption(bool, "reflow_v2_engine", reflow_v2_engine);
    const library_module = b.createModule(.{
        .root_source_file = b.path("src/reflow_parse_abi.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    library_module.addOptions("reflow_build_options", build_options);
    library_module.addImport("zig_layout", zig_layout_mod);

    const v2_options = b.addOptions();
    v2_options.addOption(bool, "reflow_v2_engine", true);
    const v2_module = b.createModule(.{
        .root_source_file = b.path("src/reflow_parse_abi.zig"),
        .target = target,
        .optimize = optimize,
        .pic = true,
    });
    v2_module.addOptions("reflow_build_options", v2_options);
    v2_module.addImport("zig_layout", zig_layout_mod);

    // Owned vendored stb implementations (`stb_truetype` for host/libc tests,
    // `stb_truetype_arena` with `ra8_stbtt_malloc` hooks, and `stb_image` over
    // `ra8_imgdec`'s arena hooks).
    const stb_tt_mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .pic = true,
        .sanitize_c = .off,
    });
    if (target.result.os.tag != .freestanding) stb_tt_mod.link_libc = true;
    stb_tt_mod.addIncludePath(b.path("../third_party/stb"));
    stb_tt_mod.addCSourceFile(.{
        .file = b.path("../third_party/stb/stb_truetype_impl.c"),
        .flags = &.{ "-std=gnu23", "-Wall", "-Wextra", "-Werror", "-Wno-unused-parameter", "-fno-strict-aliasing" },
    });
    const stb_tt_lib = b.addLibrary(.{
        .name = "stb_truetype",
        .linkage = .static,
        .root_module = stb_tt_mod,
    });
    stb_tt_lib.installHeader(b.path("../third_party/stb/stb_truetype.h"), "stb_truetype.h");

    const stb_tt_arena_src = b.addWriteFiles().add("stb_truetype_arena.c",
        \\#include "ra8_stbtt_alloc.h"
        \\#define STBTT_malloc(x, u) ra8_stbtt_malloc(x)
        \\#define STBTT_free(x, u) ra8_stbtt_free(x)
        \\#include "stb_truetype_impl.c"
        \\
    );
    const stb_tt_arena_mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .pic = true,
        .sanitize_c = .off,
    });
    if (target.result.os.tag != .freestanding) stb_tt_arena_mod.link_libc = true;
    stb_tt_arena_mod.addIncludePath(b.path("../third_party/stb"));
    stb_tt_arena_mod.addIncludePath(b.path("inc"));
    stb_tt_arena_mod.addIncludePath(core_lib.getEmittedIncludeTree());
    stb_tt_arena_mod.addIncludePath(mem_lib.getEmittedIncludeTree());
    stb_tt_arena_mod.addIncludePath(imgdec_lib.getEmittedIncludeTree());
    stb_tt_arena_mod.addCSourceFile(.{
        .file = stb_tt_arena_src,
        .flags = &.{ "-std=gnu23", "-Wall", "-Wextra", "-Werror", "-Wno-unused-parameter", "-fno-strict-aliasing" },
    });
    const stb_tt_arena_lib = b.addLibrary(.{
        .name = "stb_truetype_arena",
        .linkage = .static,
        .root_module = stb_tt_arena_mod,
    });
    stb_tt_arena_lib.installHeader(b.path("../third_party/stb/stb_truetype.h"), "stb_truetype.h");

    const stb_img_mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .pic = true,
        .sanitize_c = .off,
    });
    if (target.result.os.tag != .freestanding) stb_img_mod.link_libc = true;
    stb_img_mod.addIncludePath(b.path("../third_party/stb"));
    stb_img_mod.addIncludePath(b.path("inc"));
    stb_img_mod.addIncludePath(core_lib.getEmittedIncludeTree());
    stb_img_mod.addIncludePath(mem_lib.getEmittedIncludeTree());
    stb_img_mod.addIncludePath(imgdec_lib.getEmittedIncludeTree());
    stb_img_mod.addCSourceFile(.{
        .file = b.path("../third_party/stb/stb_image_impl.c"),
        .flags = &.{ "-std=gnu23", "-Wall", "-Wextra", "-Werror", "-Wno-unused-parameter", "-fno-strict-aliasing" },
    });
    const stb_img_lib = b.addLibrary(.{
        .name = "stb_image",
        .linkage = .static,
        .root_module = stb_img_mod,
    });
    stb_img_lib.installHeader(b.path("../third_party/stb/stb_image.h"), "stb_image.h");
    const stb_include = b.addNamedWriteFiles("stb_include");
    _ = stb_include.addCopyFile(b.path("../third_party/stb/stb_image.h"), "stb_image.h");
    _ = stb_include.addCopyFile(b.path("../third_party/stb/stb_truetype.h"), "stb_truetype.h");
    if (target.result.os.tag != .freestanding) {
        b.installArtifact(stb_tt_lib);
        b.installArtifact(stb_tt_arena_lib);
        b.installArtifact(stb_img_lib);
    }

    const library = b.addLibrary(.{
        .name = "ra8_reflow_parse",
        .linkage = .static,
        .root_module = library_module,
    });
    library.bundle_compiler_rt = library.root_module.resolved_target.?.result.os.tag != .freestanding;
    library.root_module.pic = true;
    library.link_function_sections = true;
    library.link_data_sections = true;
    library.installHeadersDirectory(b.path("inc"), "", .{});
    b.installArtifact(library);

    const v2_library = b.addLibrary(.{
        .name = "ra8_reflow_v2",
        .linkage = .static,
        .root_module = v2_module,
    });
    v2_library.bundle_compiler_rt = v2_library.root_module.resolved_target.?.result.os.tag != .freestanding;
    v2_library.root_module.pic = true;
    v2_library.link_function_sections = true;
    v2_library.link_data_sections = true;
    b.installArtifact(v2_library);

    const test_step = b.step("test", "Run Zig reflow parse and zig_layout tests");
    const test_module = b.createModule(.{
        .root_source_file = b.path("tests/reflow_parse_test.zig"),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    test_module.addImport("reflow", library_module);
    test_module.addIncludePath(library.getEmittedIncludeTree());
    test_module.addIncludePath(core_lib.getEmittedIncludeTree());
    test_module.addIncludePath(mem_lib.getEmittedIncludeTree());
    test_module.addIncludePath(imgdec_lib.getEmittedIncludeTree());
    test_module.addIncludePath(gfx_lib.getEmittedIncludeTree());
    test_module.addIncludePath(webp_lib.getEmittedIncludeTree());
    test_module.linkLibrary(stb_tt_lib);
    test_module.addImport("ra8_stbtt_guard", imgdec_dep.module("stbtt_guard"));
    const reflow_parse_test = b.addTest(.{ .root_module = test_module });
    test_step.dependOn(&b.addRunArtifact(reflow_parse_test).step);
    test_step.dependOn(&stb_tt_arena_lib.step);
    test_step.dependOn(&stb_img_lib.step);
    test_step.dependOn(&zig_layout_dep.builder.top_level_steps.get("test").?.step);
    test_step.dependOn(&v2_library.step);
}
