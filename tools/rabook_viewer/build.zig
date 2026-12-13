//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! tools/rabook_viewer -- native reader viewer (direct-call, not an emulator).
//!
//!   zig build --prefix build
//!   ./build/bin/rabook_viewer book.jof --headless --dump-ppm page0.ppm
//!
//! RA8FW-999: built through the Zig graph like every other host tool; the
//! C-era build linked the firmware's reader libraries as one ra8_reader
//! archive (comic, longstrip, the JOF read path, the SVG reflow read path,
//! epub's miniz allocator, the compression seam) and
//! took ra8_imgdec, ra8_gfx, ra8_mem, ra8_core and ra8_io as Zig archives.
//! The WebP decode stack rides the shared recipe cmake/ra8_webp_vendor.cmake
//! carries; the reader's image path calls it from reflow_image.c.
//!
//! The Cocoa window backend is macOS-only; off Apple the build compiles the
//! headless stub (src/ra8_viewer_view_stub.c), exactly the C-era split.

const std = @import("std");
const ra8_build = @import("ra8_zig_build");
const Translator = @import("translate_c").Translator;

// First-party firmware sources carry the project warning bar (NASA Power of
// 10 Rule 10) exactly as they do in the ARM and host-test builds. The reader
// archive's definitions are PUBLIC in the C-era target (MINIZ carve-downs and
// RA8_OFF_TARGET), so consumers inherit them; they ride the flag list here.
const first_party_flags = [_][]const u8{
    "-std=gnu23",       "-Wall",
    "-Wextra",          "-Werror",
    "-DRA8_OFF_TARGET", "-DMINIZ_NO_MALLOC",
    "-DMINIZ_NO_STDIO", "-DMINIZ_NO_TIME",
};

const third_party_flags = [_][]const u8{
    "-std=gnu23",            "-Wall",
    "-Wextra",               "-Werror",
    "-Wno-unused-parameter", "-fno-strict-aliasing",
    "-DRA8_OFF_TARGET",      "-DMINIZ_NO_MALLOC",
    "-DMINIZ_NO_STDIO",      "-DMINIZ_NO_TIME",
};

fn addC(b: *std.Build, mod: *std.Build.Module, root: []const u8, files: []const []const u8, flags: []const []const u8) void {
    mod.addCSourceFiles(.{ .root = b.path(root), .files = files, .flags = flags });
}

// Link all packaged Zig/C/SOUP archives and attach header-only emitted include
// trees so consumers reach every upstream library and vendored dep cleanly.
fn linkZigLibs(
    b: *std.Build,
    mod: *std.Build.Module,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    fonts_include_dir: std.Build.LazyPath,
) void {
    const book_lib = b.dependency("book", .{ .target = target, .optimize = optimize }).artifact("ra8_book");
    const comic_lib = b.dependency("comic", .{ .target = target, .optimize = optimize }).artifact("comic");
    const epub_dep = b.dependency("epub", .{ .target = target, .optimize = optimize });
    const epub_open_lib = epub_dep.artifact("ra8_epub_open");
    const epub_chapter_lib = epub_dep.artifact("ra8_epub_chapter");
    const epub_toc_lib = epub_dep.artifact("ra8_epub_toc");
    const epub_xml_lib = epub_dep.artifact("ra8_epub_xml");
    const epub_lib = epub_dep.artifact("ra8_epub");
    const epub_miniz_lib = epub_dep.artifact("ra8_epub_miniz");
    const xml_lib = b.dependency("xml", .{ .target = target, .optimize = optimize }).artifact("xml_reader");
    const reflow_dep = b.dependency("reflow", .{ .target = target, .optimize = optimize });
    const reflow_lib = reflow_dep.artifact("ra8_reflow_parse");
    const stb_img_lib = reflow_dep.artifact("stb_image");
    const stb_tt_arena_lib = reflow_dep.artifact("stb_truetype_arena");
    const webp_dep = b.dependency("webp", .{ .target = target, .optimize = optimize });
    const webp_lib = webp_dep.artifact("webp");
    const webp_vendor_lib = webp_dep.artifact("webp_vendor");
    const imgdec_lib = b.dependency("ra8_imgdec", .{ .target = target, .optimize = optimize }).artifact("ra8_imgdec");
    const gfx_lib = b.dependency("ra8_gfx", .{ .target = target, .optimize = optimize }).artifact("ra8_gfx");
    const mem_lib = b.dependency("ra8_mem", .{ .target = target, .optimize = optimize }).artifact("ra8_mem");
    const core_lib = b.dependency("ra8_core", .{ .target = target, .optimize = optimize }).artifact("ra8_core_zig");
    const arch_lib = b.dependency("ra8_arch", .{ .target = target, .optimize = optimize }).artifact("ra8_arch");
    const fmt_lib = b.dependency("ra8_fmt", .{ .target = target, .optimize = optimize }).artifact("ra8_fmt");
    const if_lib = b.dependency("ra8_if", .{ .target = target, .optimize = optimize }).artifact("if");
    // The viewer needs only the stream units: its read path drives the ra8_io
    // stream ABI, and the one KEEP/DROP member that wanted more (epub_fs.c) is
    // DROP. The narrow root is the same units=stream archive glyph_bench uses.
    const io_lib = b.dependency("ra8_io", .{ .target = target, .optimize = optimize, .units = "stream" }).artifact("ra8_io");
    const compress_dep = b.dependency("compress", .{ .target = target, .optimize = optimize });
    const compress_lib = compress_dep.artifact("compress");
    const miniz_archive_lib = compress_dep.artifact("miniz_archive");
    const jof_lib = b.dependency("jof", .{ .target = target, .optimize = optimize }).artifact("jof");
    // jof's decode path runs the JPEG backend through the C ABI, so the
    // ra8_jpeg archive rides the link beside imgdec exactly as the C-era
    // imgdec target carried it.
    const jpeg_lib = b.dependency("ra8_jpeg", .{ .target = target, .optimize = optimize }).artifact("ra8_jpeg");
    const longstrip_lib = b.dependency("longstrip", .{ .target = target, .optimize = optimize }).artifact("longstrip");
    // unarch's tar members are the Zig archives now (RA8FW-1204): the
    // .cbt / .tar.gz walker and its io seam, no compiled C.
    // RA8FW-1167 moved epub's miniz arena allocator into the ra8_epub_miniz
    // archive, so the allocator stops being a compiled C TU here and rides the
    // archive beside the miniz DEFLATE core the epub block still compiles.
    const unarch_dep = b.dependency("unarch", .{ .target = target, .optimize = optimize });
    const unarch_io_lib = unarch_dep.artifact("unarch_io");
    const unarch_tar_lib = unarch_dep.artifact("unarch_tar");

    mod.addIncludePath(fonts_include_dir);
    mod.addIncludePath(fmt_lib.getEmittedIncludeTree());
    mod.addIncludePath(unarch_dep.artifact("unarch_gzip").getEmittedIncludeTree());
    mod.addIncludePath(unarch_dep.artifact("unarch_xz").getEmittedIncludeTree());

    mod.linkLibrary(comic_lib);
    mod.linkLibrary(book_lib);
    mod.linkLibrary(epub_open_lib);
    mod.linkLibrary(epub_chapter_lib);
    mod.linkLibrary(epub_toc_lib);
    mod.linkLibrary(epub_xml_lib);
    mod.linkLibrary(epub_lib);
    mod.linkLibrary(epub_miniz_lib);
    mod.linkLibrary(xml_lib);
    mod.linkLibrary(reflow_lib);
    mod.linkLibrary(longstrip_lib);
    mod.linkLibrary(jof_lib);
    mod.linkLibrary(webp_lib);
    mod.linkLibrary(webp_vendor_lib);
    mod.linkLibrary(stb_img_lib);
    mod.linkLibrary(stb_tt_arena_lib);
    mod.linkLibrary(imgdec_lib);
    mod.linkLibrary(gfx_lib);
    mod.linkLibrary(jpeg_lib);
    mod.linkLibrary(compress_lib);
    mod.linkLibrary(miniz_archive_lib);
    mod.linkLibrary(if_lib);
    mod.linkLibrary(io_lib);
    mod.linkLibrary(unarch_tar_lib);
    mod.linkLibrary(unarch_io_lib);
    mod.linkLibrary(mem_lib);
    mod.linkLibrary(core_lib);
    mod.linkLibrary(arch_lib);
}

fn addViewerTranslatorIncludes(
    b: *std.Build,
    t: Translator,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.OptimizeMode,
    fonts_include_dir: std.Build.LazyPath,
) void {
    const book_lib = b.dependency("book", .{ .target = target, .optimize = optimize }).artifact("ra8_book");
    const comic_lib = b.dependency("comic", .{ .target = target, .optimize = optimize }).artifact("comic");
    const epub_dep = b.dependency("epub", .{ .target = target, .optimize = optimize });
    const xml_lib = b.dependency("xml", .{ .target = target, .optimize = optimize }).artifact("xml_reader");
    const reflow_dep = b.dependency("reflow", .{ .target = target, .optimize = optimize });
    const webp_dep = b.dependency("webp", .{ .target = target, .optimize = optimize });
    const imgdec_lib = b.dependency("ra8_imgdec", .{ .target = target, .optimize = optimize }).artifact("ra8_imgdec");
    const gfx_lib = b.dependency("ra8_gfx", .{ .target = target, .optimize = optimize }).artifact("ra8_gfx");
    const mem_lib = b.dependency("ra8_mem", .{ .target = target, .optimize = optimize }).artifact("ra8_mem");
    const core_lib = b.dependency("ra8_core", .{ .target = target, .optimize = optimize }).artifact("ra8_core_zig");
    const fmt_lib = b.dependency("ra8_fmt", .{ .target = target, .optimize = optimize }).artifact("ra8_fmt");
    const if_lib = b.dependency("ra8_if", .{ .target = target, .optimize = optimize }).artifact("if");
    const io_lib = b.dependency("ra8_io", .{ .target = target, .optimize = optimize, .units = "stream" }).artifact("ra8_io");
    const compress_dep = b.dependency("compress", .{ .target = target, .optimize = optimize });
    const jof_lib = b.dependency("jof", .{ .target = target, .optimize = optimize }).artifact("jof");
    const jpeg_lib = b.dependency("ra8_jpeg", .{ .target = target, .optimize = optimize }).artifact("ra8_jpeg");
    const longstrip_lib = b.dependency("longstrip", .{ .target = target, .optimize = optimize }).artifact("longstrip");
    const unarch_dep = b.dependency("unarch", .{ .target = target, .optimize = optimize });

    t.addIncludePath(b.path("inc"));
    t.addIncludePath(fonts_include_dir);
    t.addIncludePath(fmt_lib.getEmittedIncludeTree());
    t.addIncludePath(unarch_dep.artifact("unarch_gzip").getEmittedIncludeTree());
    t.addIncludePath(unarch_dep.artifact("unarch_xz").getEmittedIncludeTree());
    t.addIncludePath(book_lib.getEmittedIncludeTree());
    t.addIncludePath(comic_lib.getEmittedIncludeTree());
    t.addIncludePath(epub_dep.artifact("ra8_epub").getEmittedIncludeTree());
    t.addIncludePath(xml_lib.getEmittedIncludeTree());
    t.addIncludePath(reflow_dep.artifact("ra8_reflow_parse").getEmittedIncludeTree());
    t.addIncludePath(longstrip_lib.getEmittedIncludeTree());
    t.addIncludePath(jof_lib.getEmittedIncludeTree());
    t.addIncludePath(webp_dep.artifact("webp").getEmittedIncludeTree());
    t.addIncludePath(imgdec_lib.getEmittedIncludeTree());
    t.addIncludePath(gfx_lib.getEmittedIncludeTree());
    t.addIncludePath(jpeg_lib.getEmittedIncludeTree());
    t.addIncludePath(compress_dep.artifact("compress").getEmittedIncludeTree());
    t.addIncludePath(compress_dep.artifact("miniz_archive").getEmittedIncludeTree());
    t.addIncludePath(b.path("../../apps/shared_libs/jof/seam_shim"));
    t.addIncludePath(if_lib.getEmittedIncludeTree());
    t.addIncludePath(io_lib.getEmittedIncludeTree());
    t.addIncludePath(mem_lib.getEmittedIncludeTree());
    t.addIncludePath(core_lib.getEmittedIncludeTree());
}

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{ .default_target = ra8_build.hostDefaultTargetQuery(b) });
    // The viewer rasterises real pages, so the default build optimizes like
    // the C-era tool build did; an explicit -Doptimize still wins.
    const optimize = b.standardOptimizeOption(.{ .preferred_optimize_mode = .ReleaseFast });

    // Bake the Latin-1 Literata face via font_to_c so the reflow path renders
    // proportional serif glyphs without committing raw font hex tables.
    const fonts_dep = b.dependency("ra8_fonts", .{ .target = target, .optimize = optimize });
    const fonts_include_dir = fonts_dep.namedWriteFiles("include").getDirectory();
    const font_tool = b.dependency("font_to_c", .{});
    const gen_font = b.addRunArtifact(font_tool.artifact("font_to_c"));
    gen_font.addFileArg(fonts_dep.namedWriteFiles("assets").getDirectory().path(b, "literata_latin1.ttf"));
    const baked_font_c = gen_font.addOutputFileArg("ra8_font_literata_latin1.c");
    gen_font.addArg("g_ra8_font_literata_latin1");
    gen_font.addArg("literata_latin1.h");

    // ---- ra8_reader: the archive of firmware read-path sources ----
    // Disable C-UBSan so libra8_reader.a emits zero libubsan_rt malloc/free/mmap
    // symbols and matches check_production_surface.sh in debug builds too.
    const reader_mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .sanitize_c = .off,
    });
    reader_mod.link_libc = true;
    linkZigLibs(b, reader_mod, target, optimize, fonts_include_dir);
    reader_mod.addCSourceFile(.{ .file = baked_font_c, .flags = &third_party_flags });
    const reader = b.addLibrary(.{ .name = "ra8_reader", .linkage = .static, .root_module = reader_mod });

    // ---- rabook_viewer: C core + window backend ----
    // Off Apple the headless stub supplies the identical C ABI and reports
    // "no window" so main.c takes its existing headless branch; exactly one
    // of the two backends is ever compiled.
    const exe_sources = [_][]const u8{
        "src/main.c",
        "src/ra8_viewer_output.c",
        "src/ra8_viewer_reader.c",
        "src/ra8_viewer_host_fd.c",
        "src/ra8_viewer_comic.c",
        "src/ra8_viewer_jof.c",
        "src/ra8_viewer_reflow.c",
        "src/ra8_viewer_ppm.c",
        "../../port/posix/src/fw_if_fs_posix.c",
        "../../port/posix/src/fw_if_fs_posix_bind.c",
        "../../port/posix/src/fw_if_fs_posix_common.c",
        "../../port/posix/src/fw_if_fs_posix_stream.c",
        "../../port/posix/src/ra8_host.c",
        "../../port/posix/src/ra8_io_stream_posix.c",
        "src/ra8_viewer_view_stub.c",
    };
    const exe_mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .sanitize_c = .off,
    });
    exe_mod.link_libc = true;
    linkZigLibs(b, exe_mod, target, optimize, fonts_include_dir);
    exe_mod.addIncludePath(b.path("inc"));
    exe_mod.addIncludePath(b.path("../../port/posix/inc"));
    exe_mod.addIncludePath(b.path("../../port/posix/src"));
    addC(b, exe_mod, ".", &exe_sources, &first_party_flags);
    exe_mod.linkLibrary(reader);
    const exe = b.addExecutable(.{ .name = "rabook_viewer", .root_module = exe_mod });
    b.installArtifact(exe);

    // ---- unit targets (Zig std.testing & argv executables) ----
    const Unit = struct {
        name: []const u8,
        root_source_file: []const u8,
        header_source: []const u8,
        files: []const []const u8,
        extra_includes: []const []const u8,
        sanitize_c: bool = true,
        is_exe: bool = false,
        miniz_macros: bool = false,
    };

    const units = [_]Unit{
        .{
            .name = "test_viewer_workspace",
            .root_source_file = "tests/viewer_workspace_test.zig",
            .header_source =
            \\#include <stdalign.h>
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include <string.h>
            \\#include "ra8_attributes.h"
            \\#include "ra8_err.h"
            \\#include "ra8_viewer_reader.h"
            \\
            ,
            .files = &.{
                "src/ra8_viewer_reader.c",
                "src/ra8_viewer_host_fd.c",
                "src/ra8_viewer_comic.c",
                "src/ra8_viewer_jof.c",
                "src/ra8_viewer_reflow.c",
                "src/ra8_viewer_ppm.c",
            },
            .extra_includes = &.{"inc"},
            .is_exe = true,
        },
        .{
            .name = "test_viewer_comic_workspace",
            .root_source_file = "tests/viewer_comic_workspace_test.zig",
            .header_source =
            \\#include <stdalign.h>
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include <string.h>
            \\#include "ra8_attributes.h"
            \\#include "ra8_err.h"
            \\#include "ra8_imgdec_name.h"
            \\#include "ra8_viewer_reader.h"
            \\
            ,
            .files = &.{
                "src/ra8_viewer_reader.c",
                "src/ra8_viewer_host_fd.c",
                "src/ra8_viewer_comic.c",
                "src/ra8_viewer_jof.c",
                "src/ra8_viewer_reflow.c",
                "src/ra8_viewer_ppm.c",
            },
            .extra_includes = &.{"inc"},
            .is_exe = true,
        },
        .{
            .name = "test_viewer_output",
            .root_source_file = "tests/viewer_output_test.zig",
            .header_source =
            \\#include <signal.h>
            \\#include <stdbool.h>
            \\#include <stdint.h>
            \\#include <string.h>
            \\#include <unistd.h>
            \\#include "ra8_attributes.h"
            \\#include "ra8_err.h"
            \\#include "ra8_io_stream.h"
            \\#include "ra8_io_stream_posix.h"
            \\#include "ra8_io_stream_ram.h"
            \\#include "ra8_viewer_output_internal.h"
            \\
            ,
            .files = &.{
                "src/ra8_viewer_output.c",
                "../../port/posix/src/ra8_io_stream_posix.c",
            },
            .extra_includes = &.{ "inc", "../../port/posix/inc" },
        },
        .{
            .name = "test_viewer_reflow_workspace",
            .root_source_file = "tests/viewer_reflow_workspace_test.zig",
            .header_source =
            \\#include <fcntl.h>
            \\#include <stdalign.h>
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include <stdio.h>
            \\#include <stdlib.h>
            \\#include <string.h>
            \\#include <unistd.h>
            \\#include "book.h"
            \\#include "literata_latin1.h"
            \\#include "miniz.h"
            \\#include "ra8_attributes.h"
            \\#include "ra8_err.h"
            \\#include "ra8_gfx.h"
            \\#include "ra8_viewer_reader.h"
            \\#include "reflow.h"
            \\
            ,
            .files = &.{
                "src/ra8_viewer_reader.c",
                "src/ra8_viewer_host_fd.c",
                "src/ra8_viewer_comic.c",
                "src/ra8_viewer_jof.c",
                "src/ra8_viewer_reflow.c",
                "src/ra8_viewer_ppm.c",
            },
            .extra_includes = &.{"inc"},
            .miniz_macros = true,
        },
        .{
            .name = "test_viewer_portable_arena",
            .root_source_file = "tests/viewer_portable_arena_test.zig",
            .header_source =
            \\#include <stdalign.h>
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\#include <string.h>
            \\#include "book.h"
            \\#include "miniz.h"
            \\#include "ra8_attributes.h"
            \\#include "ra8_err.h"
            \\#include "ra8_fmt_io.h"
            \\#include "ra8_imgdec_name.h"
            \\#include "ra8_io_stream.h"
            \\#include "ra8_io_stream_ram.h"
            \\#include "ra8_stbtt_alloc.h"
            \\#include "ra8_viewer_output_internal.h"
            \\#include "ra8_viewer_reader.h"
            \\
            ,
            .files = &.{
                "src/ra8_viewer_reader.c",
                "src/ra8_viewer_comic.c",
                "src/ra8_viewer_jof.c",
                "src/ra8_viewer_reflow.c",
                "src/ra8_viewer_output.c",
            },
            .extra_includes = &.{"inc"},
            .sanitize_c = false,
            .is_exe = true,
            .miniz_macros = true,
        },
    };

    const wf_v = b.addWriteFiles();
    const test_step = b.step("test", "Run the rabook_viewer unit tests");
    var test_exes: [units.len]*std.Build.Step.Compile = undefined;
    for (units, 0..) |unit, i| {
        const hdr = wf_v.add(b.fmt("{s}_c.h", .{unit.name}), unit.header_source);
        const t: Translator = .init(b.dependency("translate_c", .{}), .{
            .c_source_file = hdr,
            .target = target,
            .optimize = optimize,
            .link_libc = true,
            .default_init = true,
        });
        t.defineCMacro("RA8_OFF_TARGET", "1");
        t.defineCMacro("static_assert", "_Static_assert");
        t.defineCMacro("alignas", "_Alignas");
        t.defineCMacro("alignof", "_Alignof");
        t.defineCMacro("nullptr", "((void*)0)");
        if (unit.miniz_macros) {
            t.defineCMacro("MINIZ_NO_MALLOC", "1");
            t.defineCMacro("MINIZ_NO_STDIO", "1");
            t.defineCMacro("MINIZ_NO_TIME", "1");
        }
        addViewerTranslatorIncludes(b, t, target, optimize, fonts_include_dir);
        for (unit.extra_includes) |inc_path| t.addIncludePath(b.path(inc_path));

        const test_exe = if (std.mem.eql(u8, unit.name, "test_viewer_portable_arena")) blk: {
            const obj_mod = b.createModule(.{
                .root_source_file = b.path(unit.root_source_file),
                .target = target,
                .optimize = optimize,
                .sanitize_c = .off,
            });
            obj_mod.link_libc = true;
            obj_mod.addImport("c", t.mod);
            const test_obj = b.addObject(.{
                .name = "viewer_portable_arena_obj",
                .root_module = obj_mod,
            });

            const tmod = b.createModule(.{
                .target = target,
                .optimize = optimize,
                .sanitize_c = .off,
            });
            tmod.link_libc = true;
            tmod.addObject(test_obj);
            linkZigLibs(b, tmod, target, optimize, fonts_include_dir);
            for (unit.extra_includes) |inc_path| tmod.addIncludePath(b.path(inc_path));
            addC(b, tmod, ".", unit.files, &first_party_flags);
            tmod.linkLibrary(reader);
            break :blk b.addExecutable(.{ .name = unit.name, .root_module = tmod });
        } else blk: {
            const tmod = b.createModule(.{
                .root_source_file = b.path(unit.root_source_file),
                .target = target,
                .optimize = optimize,
                .sanitize_c = if (unit.sanitize_c) null else .off,
            });
            tmod.link_libc = true;
            tmod.addImport("c", t.mod);
            linkZigLibs(b, tmod, target, optimize, fonts_include_dir);
            for (unit.extra_includes) |inc_path| tmod.addIncludePath(b.path(inc_path));
            addC(b, tmod, ".", unit.files, &first_party_flags);
            tmod.linkLibrary(reader);
            break :blk if (unit.is_exe)
                b.addExecutable(.{ .name = unit.name, .root_module = tmod })
            else
                b.addTest(.{ .name = unit.name, .root_module = tmod });
        };
        test_exes[i] = test_exe;
        b.installArtifact(test_exe);
    }
    // The C-era add_test set never ran the workspace JOF test bare because
    // run_workspace_test.sh drives it against a generated JOF fixture;
    // test_viewer_comic_workspace takes its CBZ on argv, and
    // test_viewer_output / test_viewer_reflow_workspace /
    // test_viewer_portable_arena are self-contained.
    test_step.dependOn(&b.addRunArtifact(test_exes[2]).step);
    test_step.dependOn(&b.addRunArtifact(test_exes[3]).step);
    test_step.dependOn(&b.addRunArtifact(test_exes[4]).step);
    const comic_test_run = b.addRunArtifact(test_exes[1]);
    comic_test_run.setCwd(b.path("."));
    comic_test_run.addArg("fixtures/sample.cbz");
    test_step.dependOn(&comic_test_run.step);

    const test_options = b.addOptions();
    test_options.addOptionPath("tool_exe", exe.getEmittedBin());
    test_options.addOptionPath("sample_cbz", b.path("fixtures/sample.cbz"));
    const ztest_mod = b.createModule(.{
        .root_source_file = b.path("tests/rabook_viewer_test.zig"),
        .target = target,
        .optimize = optimize,
    });
    ztest_mod.addOptions("tool_options", test_options);
    const ztest = b.addTest(.{ .root_module = ztest_mod });
    const run_ztest = b.addRunArtifact(ztest);
    ra8_build.configureHostTestRun(b, test_step, ztest, run_ztest);
    test_step.dependOn(&run_ztest.step);

    // ---- the C-era integration scripts, driven against the built exes ----
    const integration_step = b.step("integration", "Run the rabook_viewer integration suites");
    {
        const cmd = b.addSystemCommand(&.{ "bash", "tests/run_workspace_test.sh" });
        cmd.setCwd(b.path("."));
        cmd.addArtifactArg(test_exes[0]);
        cmd.addArg("workspace_test");
        integration_step.dependOn(&cmd.step);
    }
    {
        const cmd = b.addSystemCommand(&.{ "bash", "tests/run_corpus.sh" });
        cmd.setCwd(b.path("."));
        cmd.addArtifactArg(exe);
        integration_step.dependOn(&cmd.step);
    }
    {
        const cmd = b.addSystemCommand(&.{ "sh", "tests/check_production_surface.sh" });
        cmd.setCwd(b.path("."));
        cmd.addArg(".");
        cmd.addArtifactArg(exe);
        cmd.addArtifactArg(reader);
        cmd.addArtifactArg(test_exes[4]);
        integration_step.dependOn(&cmd.step);
    }
}
