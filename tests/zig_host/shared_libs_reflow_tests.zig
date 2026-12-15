// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig-native host unit tests ported from `apps/shared_libs/fw_reflow/tests/src/`.
//! Matches the `-Dsuite=apps`, `-Dsuite=app_reflow`, `-Dsuite=fuzz`, and `-Dfilter=...` contract.

const std = @import("std");
const fs_glob = @import("fs_glob.zig");
const paths = @import("paths.zig");
const special = @import("special_tests.zig");
const Translator = @import("translate_c").Translator;

const SuiteSpec = struct {
    name: []const u8,
    root_source_file: []const u8,
    header_source: []const u8,
    extra_include_dirs: []const []const u8 = &.{},
    is_fuzz: bool = false,
    is_v2: bool = false,
};

const common_suites = [_]SuiteSpec{
    .{
        .name = "fuzz_reflow_xml",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/fuzz_reflow_xml_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "epub.h"
        \\#include "epub_xml_shim_internal.h"
        \\#include "ra8_err.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/fw_epub/src"},
        .is_fuzz = true,
    },
    .{
        .name = "test_css",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_css_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "reflow.h"
        \\#include "reflow_css.h"
        \\
        ,
    },
    .{
        .name = "test_mcdc_reflow",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/mcdc_reflow_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "fw_gfx.h"
        \\#include "reflow_css_internal.h"
        \\#include "reflow_svg.h"
        \\
        ,
    },
    .{
        .name = "test_mcdc_reflow_svg",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/mcdc_reflow_svg_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "fw_gfx.h"
        \\#include "reflow_svg.h"
        \\#include "reflow_svg_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_font_reflow",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/ra8_fs_font_reflow_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fw_fs.h"
        \\#include "fw_gfx.h"
        \\#include "ra8_test_file.h"
        \\#include "ra8_test_file_posix.h"
        \\#include "reflow.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_sdmmc_card_reflow",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/ra8_sdmmc_card_reflow_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fw_fs.h"
        \\#include "fw_gfx.h"
        \\#include "ra8_sdmmc_spi.h"
        \\#include "ra8_test_file.h"
        \\#include "ra8_test_file_posix.h"
        \\#include "reflow.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_widget_reflow_view",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/fw_widget_reflow_view_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fw_widget.h"
        \\#include "fw_widget_reflow_view.h"
        \\
        ,
    },
    .{
        .name = "test_reflow",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "fw_gfx.h"
        \\#include "ra8_test_file.h"
        \\#include "ra8_test_file_posix.h"
        \\#include "reflow.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_align",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_align_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\extern const uint8_t  k_fixture_ahem[];
        \\extern const uint32_t k_fixture_ahem_len;
        \\#include "ra8_err.h"
        \\#include "reflow.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_api_mcdc",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_api_mcdc_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_test_file.h"
        \\#include "ra8_test_file_posix.h"
        \\#include "reflow.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_cache",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_cache_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "reflow.h"
        \\#include "reflow_cache.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_corpus",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_corpus_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "epub.h"
        \\#include "ra8_err.h"
        \\#include "ra8_test_file.h"
        \\#include "ra8_test_file_posix.h"
        \\#include "reflow.h"
        \\#include "reflow_cache.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_css_parse_mcdc",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_css_parse_mcdc_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "reflow.h"
        \\#include "reflow_css.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_css_select_mcdc",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_css_select_mcdc_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "reflow.h"
        \\#include "reflow_css.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_entities",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_entities_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "reflow.h"
        \\#include "reflow_tokenize_internal.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_face_fallback",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_face_fallback_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "reflow_internal.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_image",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_image_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "fw_gfx.h"
        \\#include "fw_jpeg_sw.h"
        \\#include "reflow_image.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_layout",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_layout_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "reflow.h"
        \\#include "reflow_internal.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_layout_content_mcdc",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_layout_content_mcdc_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\extern const uint8_t  k_fixture_ahem[];
        \\extern const uint32_t k_fixture_ahem_len;
        \\#include "ra8_err.h"
        \\#include "reflow.h"
        \\#include "reflow_image.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_layout_cov",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_layout_cov_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\extern const uint8_t  k_fixture_ahem[];
        \\extern const uint32_t k_fixture_ahem_len;
        \\#include "ra8_err.h"
        \\#include "reflow.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_layout_flow_mcdc",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_layout_flow_mcdc_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\extern const uint8_t  k_fixture_ahem[];
        \\extern const uint32_t k_fixture_ahem_len;
        \\#include "ra8_err.h"
        \\#include "reflow.h"
        \\#include "reflow_image.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_link",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_link_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "reflow.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_numeric_sanitize",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_numeric_sanitize_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "reflow.h"
        \\#include "reflow_tokenize_internal.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_parse",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_parse_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "reflow.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_render",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_render_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "fw_gfx.h"
        \\#include "fw_glyph_atlas.h"
        \\#include "reflow.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_render_cov",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_render_cov_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "fw_gfx.h"
        \\#include "reflow.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_shaping",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_shaping_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "fw_gfx.h"
        \\#include "reflow.h"
        \\#include "reflow_cache.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_svg_paint_mcdc",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_svg_paint_mcdc_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "reflow_svg_test_util.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/fw_reflow/tests/inc"},
    },
    .{
        .name = "test_reflow_svg_scan_mcdc",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_svg_scan_mcdc_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "reflow_svg_test_util.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/fw_reflow/tests/inc"},
    },
    .{
        .name = "test_reflow_svg_shape_mcdc",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_svg_shape_mcdc_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "reflow_svg_test_util.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/fw_reflow/tests/inc"},
    },
    .{
        .name = "test_reflow_table",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_table_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\extern const uint8_t  k_fixture_ahem[];
        \\extern const uint32_t k_fixture_ahem_len;
        \\#include "ra8_err.h"
        \\#include "reflow.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_tofu",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_tofu_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "reflow_internal.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_tokenize",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_tokenize_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "reflow.h"
        \\#include "reflow_tokenize_internal.h"
        \\
        ,
    },
    .{
        .name = "test_reflow_tokenize_link_mcdc",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_tokenize_link_mcdc_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\extern const uint8_t  k_fixture_ahem[];
        \\extern const uint32_t k_fixture_ahem_len;
        \\#include "ra8_err.h"
        \\#include "reflow_tokenize_test_util.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/fw_reflow/tests/inc"},
    },
    .{
        .name = "test_reflow_tokenize_scan_mcdc",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_tokenize_scan_mcdc_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "reflow_tokenize_test_util.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/fw_reflow/tests/inc"},
    },
    .{
        .name = "test_reflow_tokenize_tag_mcdc",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_tokenize_tag_mcdc_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "reflow_tokenize_test_util.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/fw_reflow/tests/inc"},
    },
    .{
        .name = "test_reflow_utf8_layout",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_utf8_layout_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "reflow_layout_test_util.h"
        \\#include "reflow_tokenize_internal.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/fw_reflow/tests/inc"},
    },
    .{
        .name = "test_reflow_v2",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_v2_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "fw_gfx.h"
        \\#include "ra8_test_file.h"
        \\#include "ra8_test_file_posix.h"
        \\#include "reflow.h"
        \\
        ,
        .is_v2 = true,
    },
    .{
        .name = "test_svg",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_svg_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "fw_gfx.h"
        \\#include "reflow_svg.h"
        \\
        ,
    },
};

fn addCommonTranslatorIncludes(
    b: *std.Build,
    translator: Translator,
    c6proto: *std.Build.Dependency,
) void {
    for (paths.test_shared_include_dirs) |dir| translator.addIncludePath(b.path(dir));
    paths.addTranslatorCommonIncludes(b, &translator);
    paths.addC6ProtoIncludes(&translator, c6proto);
}

pub fn wireReflowTests(b: *std.Build, ctx: special.SpecialContext) usize {
    var count: usize = 0;
    const wf = b.addWriteFiles();
    const repo_root = fs_glob.absolutePath(b, "..");
    const repo_root_macro = b.fmt("\"{s}\"", .{repo_root});

    for (common_suites) |spec| {
        const matched = if (spec.is_fuzz)
            special.matchesAnySuite(ctx, spec.name, &.{ "apps", "app_reflow", "fuzz" })
        else
            special.matchesAnySuite(ctx, spec.name, &.{ "apps", "app_reflow" });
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
        translator.defineCMacro("RA8_TEST_REPO_ROOT", repo_root_macro);
        translator.defineCMacro("static_assert", "_Static_assert");
        translator.defineCMacro("alignas", "_Alignas");
        translator.defineCMacro("alignof", "_Alignof");
        translator.defineCMacro("nullptr", "((void*)0)");
        for (spec.extra_include_dirs) |inc| translator.addIncludePath(b.path(inc));
        addCommonTranslatorIncludes(b, translator, ctx.bundle.c6proto);

        const mod = b.createModule(.{
            .root_source_file = b.path(spec.root_source_file),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("c", translator.mod);
        for (spec.extra_include_dirs) |inc| mod.addIncludePath(b.path(inc));
        paths.addCommonIncludes(b, mod, ctx.bundle.c6proto);

        const exe = b.addTest(.{ .name = spec.name, .root_module = mod });
        exe.use_llvm = true;
        exe.use_lld = true;
        if (spec.is_v2) {
            ctx.bundle.attachWithReflowV2(exe, ctx.target);
        } else {
            ctx.bundle.attach(exe, ctx.target);
        }
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, if (spec.is_fuzz) "fuzz" else "app_reflow", spec.name);
        count += 1;
    }

    return count;
}
