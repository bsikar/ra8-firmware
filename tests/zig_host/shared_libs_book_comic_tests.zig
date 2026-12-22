// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig-native host unit tests ported from `apps/shared_libs/{book,comic,compress,xml,zoom}/tests/src/`.
//! Matches the `-Dsuite=apps`, `-Dsuite=app_{book,comic,compress,xml,zoom}`, `-Dsuite=xml_cpp`, and `-Dfilter=...` contract.

const std = @import("std");
const repo = @import("repo.zig");
const special = @import("special_tests.zig");

const SuiteSpec = struct {
    name: []const u8,
    suite_name: []const u8,
    root_source_file: []const u8,
    also_xml_cpp: bool = false,
};

const common_suites = [_]SuiteSpec{
    // ---- compress ----
    .{
        .name = "test_ra8_compress",
        .suite_name = "app_compress",
        .root_source_file = "../apps/shared_libs/fw_compress/tests/fw_compress_test.zig",
    },
    .{
        .name = "test_ra8_vfs_compress",
        .suite_name = "app_compress",
        .root_source_file = "../libs/ra8_io/tests/ra8_vfs_compress_test.zig",
    },
    // ---- xml ----
    .{
        .name = "test_xml",
        .suite_name = "app_xml",
        .root_source_file = "../libs/fw_xml/tests/xml_c_test.zig",
    },
    .{
        .name = "test_ra8_rabook_xml_shim",
        .suite_name = "app_xml",
        .root_source_file = "../libs/fw_xml/tests/fw_rabook_xml_shim_test.zig",
        .also_xml_cpp = true,
    },
    .{
        .name = "test_ra8_rabook_xml_shim_limits",
        .suite_name = "app_xml",
        .root_source_file = "../libs/fw_xml/tests/fw_rabook_xml_shim_limits_test.zig",
        .also_xml_cpp = true,
    },
    // ---- zoom / book / comic (pure-Zig) ----
    .{
        .name = "test_zoom",
        .suite_name = "app_zoom",
        .root_source_file = "../apps/shared_libs/fw_zoom/tests/zoom_c_test.zig",
    },
    .{
        .name = "test_zoom_popup",
        .suite_name = "app_zoom",
        .root_source_file = "../apps/shared_libs/fw_zoom/tests/zoom_popup_c_test.zig",
    },
    .{
        .name = "test_zoom_sources",
        .suite_name = "app_zoom",
        .root_source_file = "../apps/shared_libs/fw_zoom/tests/zoom_sources_c_test.zig",
    },
    .{
        .name = "test_book",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/fw_book/tests/book_c_test.zig",
    },
    .{
        .name = "test_book_cov",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/fw_book/tests/book_cov_test.zig",
    },
    .{
        .name = "test_book_image_rect",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/fw_book/tests/book_image_rect_test.zig",
    },
    .{
        .name = "test_book_xhtml",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/fw_book/tests/book_xhtml_c_test.zig",
    },
    .{
        .name = "test_book_chunked",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/fw_book/tests/book_chunked_c_test.zig",
    },
    .{
        .name = "test_book_paged",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/fw_book/tests/book_paged_c_test.zig",
    },
    .{
        .name = "test_book_paged_edge",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/fw_book/tests/book_paged_edge_test.zig",
    },
    .{
        .name = "test_ra8_vmem_hugebook",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/fw_book/tests/fw_vmem_hugebook_test.zig",
    },
    .{
        .name = "test_book_stream",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/fw_book/tests/book_stream_c_test.zig",
    },
    .{
        .name = "test_book_stream_mcdc",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/fw_book/tests/book_stream_mcdc_test.zig",
    },
    .{
        .name = "test_ra8_mkbookimg_names",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/fw_book/tests/ra8_mkbookimg_names_test.zig",
    },
    .{
        .name = "test_ra8_widget_book_grid",
        .suite_name = "app_book",
        .root_source_file = "../apps/shared_libs/fw_book/tests/fw_widget_book_grid_test.zig",
    },
    .{
        .name = "test_comic_cbt",
        .suite_name = "app_comic",
        .root_source_file = "../apps/shared_libs/fw_comic/tests/comic_cbt_test.zig",
    },
    .{
        .name = "test_comic",
        .suite_name = "app_comic",
        .root_source_file = "../apps/shared_libs/fw_comic/tests/comic_test.zig",
    },
    .{
        .name = "test_comic_tiles",
        .suite_name = "app_comic",
        .root_source_file = "../apps/shared_libs/fw_comic/tests/comic_tiles_test.zig",
    },
    .{
        .name = "test_rar",
        .suite_name = "app_comic",
        .root_source_file = "../apps/shared_libs/fw_comic/tests/rar_test.zig",
    },
    .{
        .name = "test_rar5",
        .suite_name = "app_comic",
        .root_source_file = "../apps/shared_libs/fw_comic/tests/rar5_test.zig",
    },
    .{
        .name = "test_rar5_mcdc",
        .suite_name = "app_comic",
        .root_source_file = "../apps/shared_libs/fw_comic/tests/rar5_mcdc_test.zig",
    },
    .{
        .name = "test_rar5_archive",
        .suite_name = "app_comic",
        .root_source_file = "../apps/shared_libs/fw_comic/tests/rar5_archive_test.zig",
    },
    .{
        .name = "test_rabook_comic",
        .suite_name = "app_comic",
        .root_source_file = "../apps/shared_libs/fw_comic/tests/rabook_comic_test.zig",
    },
    .{
        .name = "test_rabook_comic_mcdc",
        .suite_name = "app_comic",
        .root_source_file = "../apps/shared_libs/fw_comic/tests/rabook_comic_mcdc_test.zig",
    },
};

pub fn wireBookComicAndMiscTests(b: *std.Build, ctx: special.SpecialContext) usize {
    var count: usize = 0;

    for (common_suites) |spec| {
        const matched = if (spec.also_xml_cpp)
            special.matchesAnySuite(ctx, spec.name, &.{ "apps", spec.suite_name, "xml_cpp" })
        else
            special.matchesAnySuite(ctx, spec.name, &.{ "apps", spec.suite_name });
        if (!matched) continue;

        const mod = b.createModule(.{
            .root_source_file = repo.path(b, spec.root_source_file),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        const za = ctx.bundle.zig_archives;
        mod.addImport("fw_core", za.fw_core_mod);
        mod.addImport("fw_fs", za.fw_fs_mod);
        mod.addImport("fw_mem", za.fw_mem_mod);
        mod.addImport("fw_gfx", za.fw_gfx_mod);
        mod.addImport("fw_imgdec", za.fw_imgdec_mod);
        mod.addImport("fw_jof", za.fw_jof_mod);
        mod.addImport("fw_book", za.book_mod);
        mod.addImport("fw_zoom", za.zoom_mod);
        mod.addImport("fw_comic", za.comic_mod);
        mod.addImport("fw_rabook_compile", za.rabook_compile_mod);
        mod.addImport("widget_paint_abi", za.widget_paint_abi_mod);
        mod.addImport("fw_xml", za.fw_xml_mod);
        mod.addImport("ra8_io", za.ra8_io_mod);
        mod.addImport("ra8_usb_pal", za.ra8_usb_pal_mod);
        mod.addImport("fw_compress", za.compress_mod);
        mod.addImport("fw_deflate", za.deflate_mod);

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
