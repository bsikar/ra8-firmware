// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig-native host unit tests for `apps/shared_libs/fw_reflow`.
//! Matches the `-Dsuite=apps`, `-Dsuite=app_reflow`, `-Dsuite=fuzz`, and `-Dfilter=...` contract.

const std = @import("std");
const fs_glob = @import("fs_glob.zig");
const special = @import("special_tests.zig");

const SuiteSpec = struct {
    name: []const u8,
    root_source_file: []const u8,
    is_fuzz: bool = false,
    is_v2: bool = false,
};

const common_suites = [_]SuiteSpec{
    .{
        .name = "fuzz_reflow_xml",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/fuzz_reflow_xml_test.zig",
        .is_fuzz = true,
    },
    .{
        .name = "test_css",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_css_c_test.zig",
    },
    .{
        .name = "test_mcdc_reflow",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/mcdc_reflow_test.zig",
    },
    .{
        .name = "test_mcdc_reflow_svg",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/mcdc_reflow_svg_test.zig",
    },
    .{
        .name = "test_ra8_fs_font_reflow",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/ra8_fs_font_reflow_test.zig",
    },
    .{
        .name = "test_ra8_sdmmc_card_reflow",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/ra8_sdmmc_card_reflow_test.zig",
    },
    .{
        .name = "test_ra8_widget_reflow_view",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/fw_widget_reflow_view_test.zig",
    },
    .{
        .name = "test_reflow",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_c_test.zig",
    },
    .{
        .name = "test_reflow_align",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_align_test.zig",
    },
    .{
        .name = "test_reflow_api_mcdc",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_api_mcdc_test.zig",
    },
    .{
        .name = "test_reflow_cache",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_cache_c_test.zig",
    },
    .{
        .name = "test_reflow_corpus",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_corpus_test.zig",
    },
    .{
        .name = "test_reflow_css_parse_mcdc",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_css_parse_mcdc_test.zig",
    },
    .{
        .name = "test_reflow_css_select_mcdc",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_css_select_mcdc_test.zig",
    },
    .{
        .name = "test_reflow_entities",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_entities_test.zig",
    },
    .{
        .name = "test_reflow_face_fallback",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_face_fallback_test.zig",
    },
    .{
        .name = "test_reflow_image",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_image_c_test.zig",
    },
    .{
        .name = "test_reflow_layout",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_layout_test.zig",
    },
    .{
        .name = "test_reflow_layout_content_mcdc",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_layout_content_mcdc_test.zig",
    },
    .{
        .name = "test_reflow_layout_cov",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_layout_cov_test.zig",
    },
    .{
        .name = "test_reflow_layout_flow_mcdc",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_layout_flow_mcdc_test.zig",
    },
    .{
        .name = "test_reflow_link",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_link_test.zig",
    },
    .{
        .name = "test_reflow_numeric_sanitize",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_numeric_sanitize_test.zig",
    },
    .{
        .name = "test_reflow_parse",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_parse_c_test.zig",
    },
    .{
        .name = "test_reflow_render",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_render_c_test.zig",
    },
    .{
        .name = "test_reflow_render_cov",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_render_cov_test.zig",
    },
    .{
        .name = "test_reflow_shaping",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_shaping_c_test.zig",
    },
    .{
        .name = "test_reflow_svg_paint_mcdc",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_svg_paint_mcdc_test.zig",
    },
    .{
        .name = "test_reflow_svg_scan_mcdc",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_svg_scan_mcdc_test.zig",
    },
    .{
        .name = "test_reflow_svg_shape_mcdc",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_svg_shape_mcdc_test.zig",
    },
    .{
        .name = "test_reflow_table",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_table_test.zig",
    },
    .{
        .name = "test_reflow_tofu",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_tofu_test.zig",
    },
    .{
        .name = "test_reflow_tokenize",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_tokenize_test.zig",
    },
    .{
        .name = "test_reflow_tokenize_link_mcdc",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_tokenize_link_mcdc_test.zig",
    },
    .{
        .name = "test_reflow_tokenize_scan_mcdc",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_tokenize_scan_mcdc_test.zig",
    },
    .{
        .name = "test_reflow_tokenize_tag_mcdc",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_tokenize_tag_mcdc_test.zig",
    },
    .{
        .name = "test_reflow_utf8_layout",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_utf8_layout_test.zig",
    },
    .{
        .name = "test_reflow_v2",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_v2_test.zig",
        .is_v2 = true,
    },
    .{
        .name = "test_svg",
        .root_source_file = "../apps/shared_libs/fw_reflow/tests/reflow_svg_c_test.zig",
    },
};

pub fn wireReflowTests(b: *std.Build, ctx: special.SpecialContext) usize {
    var count: usize = 0;
    const repo_root = fs_glob.absolutePath(b, "..");
    const test_opts = b.addOptions();
    test_opts.addOption([]const u8, "repo_root", repo_root);
    const za = ctx.bundle.zig_archives;

    for (common_suites) |spec| {
        const matched = if (spec.is_fuzz)
            special.matchesAnySuite(ctx, spec.name, &.{ "apps", "app_reflow", "fuzz" })
        else
            special.matchesAnySuite(ctx, spec.name, &.{ "apps", "app_reflow" });
        if (!matched) continue;

        const mod = b.createModule(.{
            .root_source_file = b.path(spec.root_source_file),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addOptions("test_build_options", test_opts);
        mod.addImport("fw_core", za.fw_core_mod);
        mod.addImport("fw_fs", za.fw_fs_mod);
        mod.addImport("fw_mem", za.fw_mem_mod);
        mod.addImport("fw_epub", za.epub_mod);
        mod.addImport("ra8_sdmmc_spi", za.sdmmc_mod);
        mod.addImport("widget_paint_abi", za.widget_paint_abi_mod);
        mod.addImport("fw_reflow", if (spec.is_v2) za.reflow_v2_mod else za.reflow_mod);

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
