// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig-native host unit tests ported from `apps/shared_libs/{book,comic,compress,xml,zoom}/tests/src/`.
//! Matches the `-Dsuite=apps`, `-Dsuite=app_{book,comic,compress,xml,zoom}`, `-Dsuite=xml_cpp`, and `-Dfilter=...` contract.

const std = @import("std");
const paths = @import("paths.zig");
const special = @import("special_tests.zig");
const Translator = @import("translate_c").Translator;

const SuiteSpec = struct {
    name: []const u8,
    suite_name: []const u8,
    root_source_file: []const u8,
    header_source: []const u8,
    extra_include_dirs: []const []const u8 = &.{},
    also_xml_cpp: bool = false,
};

const common_suites = [_]SuiteSpec{
    // ---- compress ----
    .{
        .name = "test_ra8_compress",
        .suite_name = "app_compress",
        .root_source_file = "../apps/shared_libs/compress/tests/ra8_compress_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include "miniz.h"
        \\#include "ra8_compress.h"
        \\#include "ra8_err.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/jof/seam_shim"},
    },
    .{
        .name = "test_ra8_vfs_compress",
        .suite_name = "app_compress",
        .root_source_file = "../apps/shared_libs/compress/tests/ra8_vfs_compress_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include "ra8_compress.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_io_blockdev.h"
        \\#include "ra8_io_blockdev_ram.h"
        \\#include "ra8_io_stream.h"
        \\#include "ra8_io_stream_uart.h"
        \\#include "ra8_io_stream_usbcdc.h"
        \\#include "ra8_io_vfs.h"
        \\#include "ra8_usb_pal.h"
        \\#include "ra8_vfs_compress.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/jof/seam_shim"},
    },
    // ---- xml ----
    .{
        .name = "test_xml",
        .suite_name = "app_xml",
        .root_source_file = "../apps/shared_libs/xml/tests/xml_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "xml.h"
        \\#include "xml_internal.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/xml/src"},
    },
    .{
        .name = "test_ra8_rabook_xml_shim",
        .suite_name = "app_xml",
        .root_source_file = "../apps/shared_libs/xml/tests/ra8_rabook_xml_shim_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "ra8_err.h"
        \\#include "ra8_log.h"
        \\#include "ra8_rabook_xml_shim.h"
        \\#include "ra8_rabook_xml_shim_test_internal.h"
        \\#include "rabook_compile.h"
        \\#include "xml.h"
        \\
        ,
        .extra_include_dirs = &.{ "../apps/shared_libs/rabook_compile/src", "../apps/shared_libs/xml/tests/inc" },
        .also_xml_cpp = true,
    },
    .{
        .name = "test_ra8_rabook_xml_shim_limits",
        .suite_name = "app_xml",
        .root_source_file = "../apps/shared_libs/xml/tests/ra8_rabook_xml_shim_limits_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "ra8_err.h"
        \\#include "ra8_log.h"
        \\#include "ra8_rabook_xml_shim.h"
        \\#include "ra8_rabook_xml_shim_test_internal.h"
        \\#include "rabook_compile.h"
        \\#include "xml.h"
        \\
        ,
        .extra_include_dirs = &.{ "../apps/shared_libs/rabook_compile/src", "../apps/shared_libs/xml/tests/inc" },
        .also_xml_cpp = true,
    },
    // ---- zoom ----
    .{
        .name = "test_zoom",
        .suite_name = "app_zoom",
        .root_source_file = "../apps/shared_libs/zoom/tests/zoom_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_gfx.h"
        \\#include "ra8_gfx_dither.h"
        \\#include "ra8_gfx_tone.h"
        \\#include "ra8_ui.h"
        \\#include "zoom.h"
        \\#include "zoom_internal.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/zoom/src"},
    },
    .{
        .name = "test_zoom_popup",
        .suite_name = "app_zoom",
        .root_source_file = "../apps/shared_libs/zoom/tests/zoom_popup_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_gfx.h"
        \\#include "ra8_img_arena.h"
        \\#include "reflow_image.h"
        \\#include "zoom.h"
        \\#include "zoom_mem.h"
        \\#include "zoom_popup.h"
        \\
        ,
    },
    .{
        .name = "test_zoom_sources",
        .suite_name = "app_zoom",
        .root_source_file = "../apps/shared_libs/zoom/tests/zoom_sources_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "book_paged.h"
        \\#include "ra8_err.h"
        \\#include "ra8_tile_cache.h"
        \\#include "ra8_ui.h"
        \\#include "zoom.h"
        \\#include "zoom_book.h"
        \\#include "zoom_tiles.h"
        \\
        ,
    },
    // ---- book ----
    .{
        .name = "test_book",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/book/tests/book_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "book_paged.h"
        \\#include "ra8_err.h"
        \\#include "ra8_vmem.h"
        \\#include "ra8_vsource.h"
        \\
        ,
    },
    .{
        .name = "test_book_cov",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/book/tests/book_cov_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "book_paged.h"
        \\#include "ra8_err.h"
        \\#include "ra8_vmem.h"
        \\#include "ra8_vsource.h"
        \\
        ,
    },
    .{
        .name = "test_book_image_rect",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/book/tests/book_image_rect_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "book_paged.h"
        \\#include "ra8_err.h"
        \\#include "ra8_vmem.h"
        \\#include "ra8_vsource.h"
        \\
        ,
    },
    .{
        .name = "test_book_xhtml",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/book/tests/book_xhtml_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "book_paged.h"
        \\#include "ra8_err.h"
        \\#include "ra8_vmem.h"
        \\#include "ra8_vsource.h"
        \\
        ,
    },
    .{
        .name = "test_book_chunked",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/book/tests/book_chunked_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "book_chunked.h"
        \\#include "book_paged.h"
        \\#include "miniz.h"
        \\#include "ra8_err.h"
        \\#include "ra8_log.h"
        \\#include "ra8_vmem.h"
        \\#include "ra8_vsource.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/jof/seam_shim"},
    },
    .{
        .name = "test_book_paged",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/book/tests/book_paged_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "book_chunked.h"
        \\#include "book_paged.h"
        \\#include "miniz.h"
        \\#include "ra8_err.h"
        \\#include "ra8_log.h"
        \\#include "ra8_vmem.h"
        \\#include "ra8_vsource.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/jof/seam_shim"},
    },
    .{
        .name = "test_book_paged_edge",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/book/tests/book_paged_edge_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "book_chunked.h"
        \\#include "book_paged.h"
        \\#include "miniz.h"
        \\#include "ra8_err.h"
        \\#include "ra8_log.h"
        \\#include "ra8_vmem.h"
        \\#include "ra8_vsource.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/jof/seam_shim"},
    },
    .{
        .name = "test_ra8_vmem_hugebook",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/book/tests/ra8_vmem_hugebook_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "book_chunked.h"
        \\#include "book_paged.h"
        \\#include "miniz.h"
        \\#include "ra8_err.h"
        \\#include "ra8_log.h"
        \\#include "ra8_vmem.h"
        \\#include "ra8_vsource.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/jof/seam_shim"},
    },
    .{
        .name = "test_book_stream",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/book/tests/book_stream_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "book_chunked.h"
        \\#include "book_stream.h"
        \\#include "book_stream_internal.h"
        \\#include "miniz.h"
        \\#include "ra8_compress.h"
        \\#include "ra8_err.h"
        \\#include "ra8_rabook_container.h"
        \\#include "ra8_vmem.h"
        \\
        ,
        .extra_include_dirs = &.{ "../apps/shared_libs/jof/seam_shim", "../apps/shared_libs/book/src" },
    },
    .{
        .name = "test_book_stream_mcdc",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/book/tests/book_stream_mcdc_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "book_chunked.h"
        \\#include "book_stream.h"
        \\#include "book_stream_internal.h"
        \\#include "miniz.h"
        \\#include "ra8_compress.h"
        \\#include "ra8_err.h"
        \\#include "ra8_rabook_container.h"
        \\#include "ra8_vmem.h"
        \\
        ,
        .extra_include_dirs = &.{ "../apps/shared_libs/jof/seam_shim", "../apps/shared_libs/book/src" },
    },
    .{
        .name = "test_ra8_mkbookimg_names",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/book/tests/ra8_mkbookimg_names_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "mkbookimg_names.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_log.h"
        \\
        ,
        .extra_include_dirs = &.{"../tools/mkbookimg/inc"},
    },
    .{
        .name = "test_ra8_widget_book_grid",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/book/tests/ra8_widget_book_grid_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_ui.h"
        \\#include "ra8_widget.h"
        \\#include "ra8_widget_book.h"
        \\
        ,
    },
    // ---- comic ----
    .{
        .name = "test_comic_cbt",
        .suite_name = "app_comic",
        .root_source_file = "../apps/shared_libs/comic/tests/comic_cbt_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdlib.h>
        \\#include "comic.h"
        \\#include "comic_internal.h"
        \\#include "ra8_err.h"
        \\extern const uint8_t  k_fx_xz_crc64_4k[];
        \\extern const uint32_t k_fx_xz_crc64_4k_len;
        \\extern const uint8_t  k_fx_xz_crc32[];
        \\extern const uint32_t k_fx_xz_crc32_len;
        \\extern const uint8_t  k_fx_xz_sha256[];
        \\extern const uint32_t k_fx_xz_sha256_len;
        \\extern const uint8_t  k_fx_xz_bigdict[];
        \\extern const uint32_t k_fx_xz_bigdict_len;
        \\extern const uint8_t  k_fx_xz_bomb_1m[];
        \\extern const uint32_t k_fx_xz_bomb_1m_len;
        \\extern const uint8_t  k_fx_xz_cbt[];
        \\extern const uint32_t k_fx_xz_cbt_len;
        \\const uint8_t* unarch_xz_fx_crc64_4k(size_t* out_len);
        \\const uint8_t* unarch_xz_fx_crc32(size_t* out_len);
        \\const uint8_t* unarch_xz_fx_sha256(size_t* out_len);
        \\const uint8_t* unarch_xz_fx_bigdict(size_t* out_len);
        \\const uint8_t* unarch_xz_fx_bomb_1m(size_t* out_len);
        \\const uint8_t* unarch_xz_fx_cbt(size_t* out_len);
        \\
        ,
        .extra_include_dirs = &.{ "../apps/shared_libs/comic/src", "../apps/shared_libs/unarch/tests/inc" },
    },
    .{
        .name = "test_comic",
        .suite_name = "app_comic",
        .root_source_file = "../apps/shared_libs/comic/tests/comic_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "comic.h"
        \\#include "comic_internal.h"
        \\#include "comic_tiles.h"
        \\#include "jof.h"
        \\#include "jof_produce.h"
        \\#include "ra8_err.h"
        \\#include "ra8_gfx.h"
        \\#include "ra8_img_arena.h"
        \\#include "ra8_log.h"
        \\#include "ra8_tile_cache.h"
        \\#include "reflow_image.h"
        \\#include "stb_image.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/comic/src"},
    },
    .{
        .name = "test_comic_tiles",
        .suite_name = "app_comic",
        .root_source_file = "../apps/shared_libs/comic/tests/comic_tiles_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "comic.h"
        \\#include "comic_internal.h"
        \\#include "comic_tiles.h"
        \\#include "jof.h"
        \\#include "jof_produce.h"
        \\#include "ra8_err.h"
        \\#include "ra8_gfx.h"
        \\#include "ra8_img_arena.h"
        \\#include "ra8_log.h"
        \\#include "ra8_tile_cache.h"
        \\#include "reflow_image.h"
        \\#include "stb_image.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/comic/src"},
    },
    .{
        .name = "test_rar",
        .suite_name = "app_comic",
        .root_source_file = "../apps/shared_libs/comic/tests/rar_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "comic.h"
        \\#include "ra8_err.h"
        \\#include "ra8_img_arena.h"
        \\#include "ra8_rar.h"
        \\#include "rar_fixture_layout.h"
        \\#include "stb_image.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/comic/tests/inc"},
    },
    .{
        .name = "test_rar5",
        .suite_name = "app_comic",
        .root_source_file = "../apps/shared_libs/comic/tests/rar5_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdlib.h>
        \\#include "ra8_err.h"
        \\#include "ra8_rar.h"
        \\#include "ra8_rar5.h"
        \\#include "ra8_rar5_internal.h"
        \\#include "rar5_enc_fixture.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/comic/src"},
    },
    .{
        .name = "test_rar5_mcdc",
        .suite_name = "app_comic",
        .root_source_file = "../apps/shared_libs/comic/tests/rar5_mcdc_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdlib.h>
        \\#include "ra8_err.h"
        \\#include "ra8_rar.h"
        \\#include "ra8_rar5.h"
        \\#include "ra8_rar5_internal.h"
        \\#include "rar5_enc_fixture.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/comic/src"},
    },
    .{
        .name = "test_rar5_archive",
        .suite_name = "app_comic",
        .root_source_file = "../apps/shared_libs/comic/tests/rar5_archive_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdlib.h>
        \\#include "comic.h"
        \\#include "ra8_err.h"
        \\#include "ra8_img_arena.h"
        \\#include "ra8_rar.h"
        \\#include "ra8_rar5.h"
        \\#include "ra8_rar5_internal.h"
        \\#include "rar5_enc_fixture.h"
        \\#include "stb_image.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/comic/src"},
    },
    .{
        .name = "test_rabook_comic",
        .suite_name = "app_comic",
        .root_source_file = "../apps/shared_libs/comic/tests/rabook_comic_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "book_chunked.h"
        \\#include "miniz.h"
        \\#include "ra8_compress.h"
        \\#include "ra8_err.h"
        \\#include "ra8_rabook_comic.h"
        \\#include "ra8_rabook_container.h"
        \\#include "ra8_webp_arena.h"
        \\#include "reflow_image.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/jof/seam_shim"},
    },
    .{
        .name = "test_rabook_comic_mcdc",
        .suite_name = "app_comic",
        .root_source_file = "../apps/shared_libs/comic/tests/rabook_comic_mcdc_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "book_chunked.h"
        \\#include "miniz.h"
        \\#include "ra8_compress.h"
        \\#include "ra8_err.h"
        \\#include "ra8_rabook_comic.h"
        \\#include "ra8_rabook_container.h"
        \\#include "ra8_webp_arena.h"
        \\#include "reflow_image.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/jof/seam_shim"},
    },
};

fn addCommonTranslatorIncludes(
    b: *std.Build,
    translator: Translator,
    esp_hosted: *std.Build.Dependency,
) void {
    for (paths.test_shared_include_dirs) |dir| translator.addIncludePath(b.path(dir));
    for (paths.common_include_dirs) |dir| translator.addIncludePath(b.path(dir));
    for (paths.esp_hosted_include_subdirs) |sub| translator.addIncludePath(esp_hosted.path(sub));
}

pub fn wireBookComicAndMiscTests(b: *std.Build, ctx: special.SpecialContext) usize {
    var count: usize = 0;
    const wf = b.addWriteFiles();

    for (common_suites) |spec| {
        const matched = if (spec.also_xml_cpp)
            special.matchesAnySuite(ctx.suite, ctx.filter, spec.name, &.{ "apps", spec.suite_name, "xml_cpp" })
        else
            special.matchesAnySuite(ctx.suite, ctx.filter, spec.name, &.{ "apps", spec.suite_name });
        if (!matched) continue;

        const hdr = wf.add(b.fmt("{s}_c.h", .{spec.name}), spec.header_source);
        const translator: Translator = .init(b.dependency("translate_c", .{}), .{
            .c_source_file = hdr,
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .default_init = true,
        });
        translator.defineCMacro("RA8_OFF_TARGET", "1");
        translator.defineCMacro("UNIT_TEST", "1");
        translator.defineCMacro("static_assert", "_Static_assert");
        translator.defineCMacro("alignas", "_Alignas");
        translator.defineCMacro("alignof", "_Alignof");
        translator.defineCMacro("nullptr", "((void*)0)");
        for (spec.extra_include_dirs) |inc| translator.addIncludePath(b.path(inc));
        addCommonTranslatorIncludes(b, translator, ctx.bundle.esp_hosted);

        const mod = b.createModule(.{
            .root_source_file = b.path(spec.root_source_file),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("c", translator.mod);
        for (spec.extra_include_dirs) |inc| mod.addIncludePath(b.path(inc));
        paths.addCommonIncludes(b, mod, ctx.bundle.esp_hosted);

        const exe = b.addTest(.{ .name = spec.name, .root_module = mod });
        exe.use_llvm = true;
        exe.use_lld = true;
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, if (spec.also_xml_cpp) "xml_cpp" else spec.suite_name, spec.name);
        count += 1;
    }

    return count;
}
