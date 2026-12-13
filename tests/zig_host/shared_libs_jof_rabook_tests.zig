// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig-native host unit tests ported from `apps/shared_libs/{jof,rabook_compile,rabook_import}/tests/src/`.
//! Matches the `-Dsuite=apps`, `-Dsuite=app_{jof,rabook_compile,rabook_import}`, `-Dsuite=fuzz`, and `-Dfilter=...` contract.

const std = @import("std");
const fs_glob = @import("fs_glob.zig");
const paths = @import("paths.zig");
const special = @import("special_tests.zig");
const Translator = @import("translate_c").Translator;

const SuiteSpec = struct {
    name: []const u8,
    suite_name: []const u8,
    root_source_file: []const u8,
    header_source: []const u8,
    extra_include_dirs: []const []const u8 = &.{},
    needs_rabook_fixture: bool = false,
    miniz_macros: bool = false,
    is_fuzz: bool = false,
};

const common_suites = [_]SuiteSpec{
    // ---- jof ----
    .{
        .name = "fuzz_jof",
        .suite_name = "app_jof",
        .root_source_file = "../apps/shared_libs/jof/tests/fuzz_jof_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "jof.h"
        \\#include "ra8_err.h"
        \\
        ,
        .miniz_macros = true,
        .is_fuzz = true,
    },
    .{
        .name = "fuzz_jof_produce",
        .suite_name = "app_jof",
        .root_source_file = "../apps/shared_libs/jof/tests/fuzz_jof_produce_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "jof.h"
        \\#include "jof_produce.h"
        \\#include "ra8_err.h"
        \\
        ,
        .miniz_macros = true,
        .is_fuzz = true,
    },
    .{
        .name = "test_jof",
        .suite_name = "app_jof",
        .root_source_file = "../apps/shared_libs/jof/tests/jof_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "jof.h"
        \\#include "ra8_compress.h"
        \\#include "ra8_err.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/jof/seam_shim"},
        .miniz_macros = true,
    },
    .{
        .name = "test_jof_audit",
        .suite_name = "app_jof",
        .root_source_file = "../apps/shared_libs/jof/tests/jof_audit_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "jof_audit.h"
        \\
        ,
        .miniz_macros = true,
    },
    .{
        .name = "test_jof_edges",
        .suite_name = "app_jof",
        .root_source_file = "../apps/shared_libs/jof/tests/jof_edges_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "jof.h"
        \\#include "jof_produce.h"
        \\#include "ra8_err.h"
        \\
        ,
        .miniz_macros = true,
    },
    .{
        .name = "test_jof_png_hostile",
        .suite_name = "app_jof",
        .root_source_file = "../apps/shared_libs/jof/tests/jof_png_hostile_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "jof.h"
        \\#include "jof_internal.h"
        \\#include "jof_png_hostile_fixture.h"
        \\#include "jof_produce.h"
        \\#include "ra8_err.h"
        \\
        ,
        .extra_include_dirs = &.{ "../apps/shared_libs/jof/tests/inc", "../apps/shared_libs/jof/seam_shim" },
        .miniz_macros = true,
    },
    .{
        .name = "test_jof_probe_dims",
        .suite_name = "app_jof",
        .root_source_file = "../apps/shared_libs/jof/tests/jof_probe_dims_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "jof.h"
        \\#include "jof_produce.h"
        \\#include "ra8_err.h"
        \\
        ,
        .miniz_macros = true,
    },
    .{
        .name = "test_jof_produce",
        .suite_name = "app_jof",
        .root_source_file = "../apps/shared_libs/jof/tests/jof_produce_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "jof.h"
        \\#include "jof_produce.h"
        \\#include "ra8_err.h"
        \\#include "ra8_img_arena.h"
        \\#include "ra8_jpeg_sw.h"
        \\#include "stb_image.h"
        \\
        ,
        .miniz_macros = true,
    },
    .{
        .name = "test_jof_produce_guards",
        .suite_name = "app_jof",
        .root_source_file = "../apps/shared_libs/jof/tests/jof_produce_guards_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "jof.h"
        \\#include "jof_internal.h"
        \\#include "jof_produce.h"
        \\#include "ra8_err.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/jof/seam_shim"},
        .miniz_macros = true,
    },
    .{
        .name = "test_jof_produce_reject",
        .suite_name = "app_jof",
        .root_source_file = "../apps/shared_libs/jof/tests/jof_produce_reject_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "jof.h"
        \\#include "jof_produce.h"
        \\#include "ra8_err.h"
        \\
        ,
        .miniz_macros = true,
    },
    .{
        .name = "test_jof_produce_webp",
        .suite_name = "app_jof",
        .root_source_file = "../apps/shared_libs/jof/tests/jof_produce_webp_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "jof.h"
        \\#include "jof_produce.h"
        \\#include "ra8_err.h"
        \\
        ,
        .miniz_macros = true,
    },
    // ---- rabook_compile ----
    .{
        .name = "test_ra8_rabook_color_parity",
        .suite_name = "app_rabook_compile",
        .root_source_file = "../apps/shared_libs/rabook_compile/tests/ra8_rabook_color_parity_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_img_arena.h"
        \\#include "ra8_log.h"
        \\#include "ra8_rabook_gray4.h"
        \\#include "rabook_color_parity_fixture.h"
        \\#include "stb_image.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/rabook_compile/tests/inc"},
    },
    .{
        .name = "test_ra8_rabook_downscale_parity",
        .suite_name = "app_rabook_compile",
        .root_source_file = "../apps/shared_libs/rabook_compile/tests/ra8_rabook_downscale_parity_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_log.h"
        \\#include "ra8_rabook_gray4.h"
        \\#include "rabook_downscale_parity_fixture.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/rabook_compile/tests/inc"},
    },
    .{
        .name = "test_rabook_compile",
        .suite_name = "app_rabook_compile",
        .root_source_file = "../apps/shared_libs/rabook_compile/tests/rabook_compile_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "ra8_err.h"
        \\#include "ra8_log.h"
        \\#include "ra8_rabook_xml_shim.h"
        \\#include "rabook_compile.h"
        \\#include "rabook_compile_test_fixture.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/rabook_compile/tests/inc"},
        .needs_rabook_fixture = true,
    },
    .{
        .name = "test_rabook_compile_cov",
        .suite_name = "app_rabook_compile",
        .root_source_file = "../apps/shared_libs/rabook_compile/tests/rabook_compile_cov_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "ra8_err.h"
        \\#include "ra8_log.h"
        \\#include "rabook_compile.h"
        \\
        ,
    },
    .{
        .name = "test_rabook_compile_stream",
        .suite_name = "app_rabook_compile",
        .root_source_file = "../apps/shared_libs/rabook_compile/tests/rabook_compile_stream_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "ra8_err.h"
        \\#include "ra8_log.h"
        \\#include "rabook_compile.h"
        \\#include "rabook_compile_test_fixture.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/rabook_compile/tests/inc"},
        .needs_rabook_fixture = true,
    },
    .{
        .name = "test_rabook_container",
        .suite_name = "app_rabook_compile",
        .root_source_file = "../apps/shared_libs/rabook_compile/tests/rabook_container_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "ra8_compress.h"
        \\#include "ra8_err.h"
        \\#include "ra8_rabook_container.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/jof/seam_shim"},
        .miniz_macros = true,
    },
    .{
        .name = "test_rabook_gray4",
        .suite_name = "app_rabook_compile",
        .root_source_file = "../apps/shared_libs/rabook_compile/tests/rabook_gray4_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_log.h"
        \\#include "ra8_rabook_gray4.h"
        \\
        ,
    },
    .{
        .name = "test_rabook_pipeline",
        .suite_name = "app_rabook_compile",
        .root_source_file = "../apps/shared_libs/rabook_compile/tests/rabook_pipeline_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "epub.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_log.h"
        \\#include "ra8_rabook_pipeline.h"
        \\#include "rabook_compile.h"
        \\extern const uint8_t  s_parity_epub[];
        \\extern const uint32_t k_parity_epub_len;
        \\extern const uint8_t  s_parity_golden[];
        \\extern const uint32_t k_parity_golden_len;
        \\extern const uint8_t  s_parity_golden_noimg[];
        \\extern const uint32_t k_parity_golden_noimg_len;
        \\extern const uint8_t  s_realbook_epub[];
        \\extern const uint32_t k_realbook_epub_len;
        \\extern const uint8_t  s_realbook_golden_noimg[];
        \\extern const uint32_t k_realbook_golden_noimg_len;
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/rabook_compile/tests/inc"},
    },
    .{
        .name = "test_rabook_pipeline_err",
        .suite_name = "app_rabook_compile",
        .root_source_file = "../apps/shared_libs/rabook_compile/tests/rabook_pipeline_err_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "epub.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_img_arena.h"
        \\#include "ra8_log.h"
        \\#include "ra8_rabook_pipeline.h"
        \\#include "rabook_compile.h"
        \\#include "reflow_image.h"
        \\
        ,
    },
    .{
        .name = "test_rabook_raster",
        .suite_name = "app_rabook_compile",
        .root_source_file = "../apps/shared_libs/rabook_compile/tests/rabook_raster_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "ra8_err.h"
        \\#include "ra8_jpeg_sw.h"
        \\#include "ra8_rabook_raster.h"
        \\#include "ra8_webp_arena.h"
        \\#include "reflow_image.h"
        \\
        ,
    },
    // ---- rabook_import ----
    .{
        .name = "test_rabook_import_crc",
        .suite_name = "app_rabook_import",
        .root_source_file = "../apps/shared_libs/rabook_import/tests/rabook_import_crc_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "rabook_import_internal.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/rabook_import/src"},
    },
    .{
        .name = "test_rabook_import",
        .suite_name = "app_rabook_import",
        .root_source_file = "../apps/shared_libs/rabook_import/tests/rabook_import_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_log.h"
        \\#include "rabook_import.h"
        \\
        ,
    },
    .{
        .name = "test_rabook_import_streamed",
        .suite_name = "app_rabook_import",
        .root_source_file = "../apps/shared_libs/rabook_import/tests/rabook_import_streamed_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "epub.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_img_arena.h"
        \\#include "ra8_log.h"
        \\#include "ra8_rabook_pipeline.h"
        \\#include "ra8_vmem.h"
        \\#include "rabook_import_compiler.h"
        \\extern const uint8_t  s_parity_epub[];
        \\extern const uint32_t k_parity_epub_len;
        \\extern const uint8_t  s_parity_golden[];
        \\extern const uint32_t k_parity_golden_len;
        \\extern const uint8_t  s_parity_golden_noimg[];
        \\extern const uint32_t k_parity_golden_noimg_len;
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/rabook_compile/tests/inc"},
    },
    .{
        .name = "test_rabook_import_m33",
        .suite_name = "app_rabook_import",
        .root_source_file = "../apps/shared_libs/rabook_import/tests/rabook_import_m33_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "book.h"
        \\#include "epub.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_img_arena.h"
        \\#include "ra8_log.h"
        \\#include "ra8_rabook_pipeline.h"
        \\#include "ra8_vmem.h"
        \\#include "rabook_import_compiler.h"
        \\extern const uint8_t  s_parity_epub[];
        \\extern const uint32_t k_parity_epub_len;
        \\extern const uint8_t  s_parity_golden[];
        \\extern const uint32_t k_parity_golden_len;
        \\extern const uint8_t  s_parity_golden_noimg[];
        \\extern const uint32_t k_parity_golden_noimg_len;
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/rabook_compile/tests/inc"},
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

pub fn wireJofAndRabookTests(b: *std.Build, ctx: special.SpecialContext) usize {
    var count: usize = 0;
    const wf = b.addWriteFiles();

    const fix_hdr = wf.add("rabook_compile_fixture_c.h",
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
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = true,
        .default_init = true,
    });
    fix_t.defineCMacro("RA8_OFF_TARGET", "1");
    fix_t.defineCMacro("UNIT_TEST", "1");
    fix_t.defineCMacro("static_assert", "_Static_assert");
    fix_t.defineCMacro("alignas", "_Alignas");
    fix_t.defineCMacro("alignof", "_Alignof");
    fix_t.defineCMacro("nullptr", "((void*)0)");
    fix_t.addIncludePath(b.path("../apps/shared_libs/rabook_compile/tests/inc"));
    addCommonTranslatorIncludes(b, fix_t, ctx.bundle.esp_hosted);
    const fix_mod = b.createModule(.{
        .root_source_file = b.path("../apps/shared_libs/rabook_compile/tests/rabook_compile_test_fixture.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    fix_mod.addImport("c", fix_t.mod);
    const fix_obj = b.addObject(.{
        .name = "rabook_compile_test_fixture",
        .root_module = fix_mod,
    });

    for (common_suites) |spec| {
        const matched = if (spec.is_fuzz)
            special.matchesAnySuite(ctx.suite, ctx.filter, spec.name, &.{ "apps", spec.suite_name, "fuzz" })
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
        if (spec.miniz_macros) {
            translator.defineCMacro("MINIZ_NO_ARCHIVE_APIS", "1");
            translator.defineCMacro("MINIZ_NO_MALLOC", "1");
            translator.defineCMacro("MINIZ_NO_STDIO", "1");
            translator.defineCMacro("MINIZ_NO_TIME", "1");
        }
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
        if (spec.needs_rabook_fixture) mod.addObject(fix_obj);

        const exe = b.addTest(.{ .name = spec.name, .root_module = mod });
        exe.use_llvm = true;
        exe.use_lld = true;
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, if (spec.is_fuzz) "fuzz" else spec.suite_name, spec.name);
        count += 1;
    }

    return count;
}
