// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig-native host unit tests ported from `apps/shared_libs/{epub,unarch}/tests/src/`.
//! Matches `-Dsuite=apps`, `-Dsuite=app_{epub,unarch}`, `-Dsuite=xml_cpp`, `-Dsuite=fuzz`, and `-Dfilter=...`.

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
    needs_miniz_patch: bool = false,
    also_xml_cpp: bool = false,
    is_fuzz: bool = false,
};

const common_suites = [_]SuiteSpec{
    // ---- unarch ----
    .{
        .name = "fuzz_unarch_gzip",
        .suite_name = "app_unarch",
        .root_source_file = "../apps/shared_libs/unarch/tests/fuzz_unarch_gzip_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "unarch_gzip.h"
        \\#include "unarch_io.h"
        \\
        ,
        .is_fuzz = true,
    },
    .{
        .name = "fuzz_unarch_tar",
        .suite_name = "app_unarch",
        .root_source_file = "../apps/shared_libs/unarch/tests/fuzz_unarch_tar_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "unarch_io.h"
        \\#include "unarch_tar.h"
        \\
        ,
        .is_fuzz = true,
    },
    .{
        .name = "fuzz_unarch_xz",
        .suite_name = "app_unarch",
        .root_source_file = "../apps/shared_libs/unarch/tests/fuzz_unarch_xz_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "unarch_io.h"
        \\#include "unarch_xz.h"
        \\
        ,
        .is_fuzz = true,
    },
    .{
        .name = "test_unarch_gzip",
        .suite_name = "app_unarch",
        .root_source_file = "../apps/shared_libs/unarch/tests/unarch_gzip_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "miniz.h"
        \\#include "ra8_decomp_limits.h"
        \\#include "ra8_err.h"
        \\#include "unarch_gzip.h"
        \\#include "unarch_io.h"
        \\
        ,
        .needs_miniz_patch = true,
    },
    .{
        .name = "test_unarch_tar",
        .suite_name = "app_unarch",
        .root_source_file = "../apps/shared_libs/unarch/tests/unarch_tar_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_decomp_limits.h"
        \\#include "ra8_err.h"
        \\#include "unarch_io.h"
        \\#include "unarch_tar.h"
        \\#include "unarch_tar_fixture.h"
        \\#include "unarch_tar_internal.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/unarch/tests/inc"},
    },
    .{
        .name = "test_unarch_xz",
        .suite_name = "app_unarch",
        .root_source_file = "../apps/shared_libs/unarch/tests/unarch_xz_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_decomp_limits.h"
        \\#include "ra8_err.h"
        \\#include "ra8_imgdec_scratch.h"
        \\#include "unarch_io.h"
        \\#include "unarch_xz.h"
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
        \\#include "unarch_xz_pool.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/unarch/tests/inc"},
    },
    // ---- epub ----
    .{
        .name = "fuzz_epub",
        .suite_name = "app_epub",
        .root_source_file = "../apps/shared_libs/epub/tests/fuzz_epub_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "epub.h"
        \\#include "ra8_err.h"
        \\
        ,
        .is_fuzz = true,
    },
    .{
        .name = "test_epub",
        .suite_name = "app_epub",
        .root_source_file = "../apps/shared_libs/epub/tests/epub_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "epub.h"
        \\#include "ra8_attributes.h"
        \\#include "miniz.h"
        \\#include "epub_internal.h"
        \\#include "ra8_err.h"
        \\#include "reflow.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/epub/src"},
        .needs_miniz_patch = true,
    },
    .{
        .name = "test_epub_chapter",
        .suite_name = "app_epub",
        .root_source_file = "../apps/shared_libs/epub/tests/epub_chapter_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "epub.h"
        \\#include "ra8_attributes.h"
        \\#include "miniz.h"
        \\#include "epub_internal.h"
        \\#include "ra8_err.h"
        \\#include "reflow.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/epub/src"},
        .needs_miniz_patch = true,
    },
    .{
        .name = "test_epub_chapter_cov",
        .suite_name = "app_epub",
        .root_source_file = "../apps/shared_libs/epub/tests/epub_chapter_cov_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "epub.h"
        \\#include "ra8_attributes.h"
        \\#include "miniz.h"
        \\#include "epub_internal.h"
        \\#include "ra8_err.h"
        \\#include "stb_truetype.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/epub/src"},
        .needs_miniz_patch = true,
    },
    .{
        .name = "test_epub_entry",
        .suite_name = "app_epub",
        .root_source_file = "../apps/shared_libs/epub/tests/epub_entry_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "epub.h"
        \\#include "epub_entry.h"
        \\#include "miniz.h"
        \\#include "ra8_err.h"
        \\
        ,
        .needs_miniz_patch = true,
    },
    .{
        .name = "test_epub_fs",
        .suite_name = "app_epub",
        .root_source_file = "../apps/shared_libs/epub/tests/epub_fs_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "epub.h"
        \\#include "epub_fs.h"
        \\#include "epub_fs_internal.h"
        \\#include "miniz.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/epub/src"},
        .needs_miniz_patch = true,
    },
    .{
        .name = "test_epub_guards",
        .suite_name = "app_epub",
        .root_source_file = "../apps/shared_libs/epub/tests/epub_guards_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "epub.h"
        \\#include "miniz.h"
        \\#include "ra8_err.h"
        \\#include "reflow.h"
        \\
        ,
        .needs_miniz_patch = true,
    },
    .{
        .name = "test_epub_img_tiles",
        .suite_name = "app_epub",
        .root_source_file = "../apps/shared_libs/epub/tests/epub_img_tiles_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "epub.h"
        \\#include "epub_img_tiles.h"
        \\#include "jof.h"
        \\#include "jof_produce.h"
        \\#include "miniz.h"
        \\#include "ra8_err.h"
        \\#include "ra8_tile_cache.h"
        \\#include "reflow_types.h"
        \\
        ,
        .needs_miniz_patch = true,
    },
    .{
        .name = "test_epub_miniz_alloc",
        .suite_name = "app_epub",
        .root_source_file = "../apps/shared_libs/epub/tests/epub_miniz_alloc_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "epub_miniz_alloc.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/epub/src"},
    },
    .{
        .name = "test_epub_open",
        .suite_name = "app_epub",
        .root_source_file = "../apps/shared_libs/epub/tests/epub_open_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "epub.h"
        \\#include "ra8_attributes.h"
        \\#include "miniz.h"
        \\#include "epub_internal.h"
        \\#include "ra8_err.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/epub/src"},
        .needs_miniz_patch = true,
    },
    .{
        .name = "test_epub_open_cov",
        .suite_name = "app_epub",
        .root_source_file = "../apps/shared_libs/epub/tests/epub_open_cov_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "epub.h"
        \\#include "miniz.h"
        \\#include "ra8_err.h"
        \\
        ,
        .needs_miniz_patch = true,
    },
    .{
        .name = "test_epub_open_extract_cov",
        .suite_name = "app_epub",
        .root_source_file = "../apps/shared_libs/epub/tests/epub_open_extract_cov_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "epub.h"
        \\#include "miniz.h"
        \\#include "ra8_err.h"
        \\
        ,
        .needs_miniz_patch = true,
    },
    .{
        .name = "test_epub_streaming",
        .suite_name = "app_epub",
        .root_source_file = "../apps/shared_libs/epub/tests/epub_streaming_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "epub.h"
        \\#include "miniz.h"
        \\#include "ra8_err.h"
        \\#include "ra8_vmem.h"
        \\#include "ra8_vmem_stream.h"
        \\#include "ra8_vsource.h"
        \\
        ,
        .needs_miniz_patch = true,
    },
    .{
        .name = "test_epub_tile_prefetch",
        .suite_name = "app_epub",
        .root_source_file = "../apps/shared_libs/epub/tests/epub_tile_prefetch_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "epub_img_tiles.h"
        \\#include "jof.h"
        \\#include "ra8_err.h"
        \\#include "ra8_tile_cache.h"
        \\
        ,
    },
    .{
        .name = "test_epub_xml_shim",
        .suite_name = "app_epub",
        .root_source_file = "../apps/shared_libs/epub/tests/epub_xml_shim_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "epub.h"
        \\#include "epub_xml_shim_internal.h"
        \\#include "ra8_err.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/epub/src"},
        .also_xml_cpp = true,
    },
    .{
        .name = "test_epub_xml_shim_cov2",
        .suite_name = "app_epub",
        .root_source_file = "../apps/shared_libs/epub/tests/epub_xml_shim_cov2_c_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "epub.h"
        \\#include "epub_xml_shim_internal.h"
        \\#include "ra8_err.h"
        \\
        ,
        .extra_include_dirs = &.{"../apps/shared_libs/epub/src"},
        .also_xml_cpp = true,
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

pub fn wireEpubAndUnarchTests(b: *std.Build, ctx: special.SpecialContext) usize {
    var count: usize = 0;
    const wf = b.addWriteFiles();
    const repo_root = fs_glob.absolutePath(b, "..");
    const repo_root_macro = b.fmt("\"{s}\"", .{repo_root});

    // Strip `#pragma once` from third_party/miniz/miniz.h into an isolated cache dir
    // so Aro translate-c retains every mz_* declaration without editing vendored files.
    const patch_miniz = b.addSystemCommand(&.{ "sh", "-c", "{ echo '#ifndef RA8_PATCHED_MINIZ_H'; echo '#define RA8_PATCHED_MINIZ_H'; sed 's/#pragma once//g' \"$1\"; echo '#endif'; } > \"$2\"", "--" });
    patch_miniz.addFileArg(b.path("../apps/shared_libs/third_party/miniz/miniz.h"));
    const patched_miniz_h = patch_miniz.addOutputFileArg("miniz.h");
    const patched_miniz_dir = patched_miniz_h.dirname();

    for (common_suites) |spec| {
        const matched = if (spec.is_fuzz)
            special.matchesAnySuite(ctx.suite, ctx.filter, spec.name, &.{ "apps", spec.suite_name, "fuzz" })
        else if (spec.also_xml_cpp)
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
        translator.defineCMacro("RA8_TEST_REPO_ROOT", repo_root_macro);
        translator.defineCMacro("static_assert", "_Static_assert");
        translator.defineCMacro("alignas", "_Alignas");
        translator.defineCMacro("alignof", "_Alignof");
        translator.defineCMacro("nullptr", "((void*)0)");
        if (spec.needs_miniz_patch) translator.addIncludePath(patched_miniz_dir);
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
        const suite_label = if (spec.is_fuzz) "fuzz" else if (spec.also_xml_cpp) "xml_cpp" else spec.suite_name;
        special.recordTest(b, ctx.manifest, suite_label, spec.name);
        count += 1;
    }

    const probe_hdr = wf.add("epub_probe_c.h",
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "epub.h"
        \\#include "ra8_err.h"
        \\
    );
    const probe_t: Translator = .init(b.dependency("translate_c", .{}), .{
        .c_source_file = probe_hdr,
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = true,
        .default_init = true,
    });
    probe_t.defineCMacro("RA8_OFF_TARGET", "1");
    probe_t.defineCMacro("static_assert", "_Static_assert");
    probe_t.defineCMacro("alignas", "_Alignas");
    probe_t.defineCMacro("alignof", "_Alignof");
    probe_t.defineCMacro("nullptr", "((void*)0)");
    addCommonTranslatorIncludes(b, probe_t, ctx.bundle.esp_hosted);
    const probe_mod = b.createModule(.{
        .root_source_file = b.path("../apps/shared_libs/epub/tests/epub_probe.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    probe_mod.addImport("c", probe_t.mod);
    paths.addCommonIncludes(b, probe_mod, ctx.bundle.esp_hosted);
    const probe_exe = b.addExecutable(.{ .name = "epub_probe", .root_module = probe_mod });
    probe_exe.use_llvm = true;
    probe_exe.use_lld = true;
    ctx.bundle.attach(probe_exe, ctx.target);
    const install_probe = b.addInstallArtifact(probe_exe, .{});
    b.step("epub-probe", "Build the host EPUB probe diagnostic tool").dependOn(&install_probe.step);

    return count;
}
