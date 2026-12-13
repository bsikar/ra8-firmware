//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Root-graph SOUP inventory, host suite wiring, and per-TU flag sets for all
//! five third-party trees under `apps/shared_libs/third_party/` (RA8FW-339,
//! RA8FW-1478): `xz_embedded`, `miniz`, `stb`, `libwebp`, and `litehtml` +
//! `gumbo`. Nothing in CMake is changed or deleted; CMake stays authoritative.

const std = @import("std");
const host_flags = @import("host_flags.zig");
const Translator = @import("translate_c").Translator;

pub const Slice = struct {
    name: []const u8,
    porting_header: []const u8,
    zig_suite_path: []const u8,
};

pub const slice = Slice{
    .name = "xz_embedded",
    .porting_header = "apps/shared_libs/unarch/inc/xz_config.h",
    .zig_suite_path = "apps/shared_libs/unarch/tests/unarch_xz_test.zig",
};

/// Vendored decode-only xz-embedded TUs (`RA8_XZ_THIRD_PARTY`).
pub const c_sources = [_][]const u8{
    "apps/shared_libs/third_party/xz_embedded/xz_crc32.c",
    "apps/shared_libs/third_party/xz_embedded/xz_crc64.c",
    "apps/shared_libs/third_party/xz_embedded/xz_dec_lzma2.c",
    "apps/shared_libs/third_party/xz_embedded/xz_dec_stream.c",
};

pub const first_party_sources = [_][]const u8{};

pub const include_paths = [_][]const u8{
    "apps/shared_libs/third_party/xz_embedded",
    "apps/shared_libs/unarch/inc",
    "apps/shared_libs/unarch/tests/inc",
    "libs/ra8_core/inc",
    "libs/ra8_imgdec/inc",
    "libs/ra8_mem/inc",
    "tests/support/inc",
    "tests/fixtures/inc",
    "tests/mocks/inc",
};

pub const first_party_flags = host_flags.c_flags ++ [_][]const u8{"-Wconversion"};

/// Narrow xz-embedded SOUP flags (`tests/cmake/core_hal.cmake`).
pub const soup_flags = first_party_flags ++ [_][]const u8{
    "-Wno-conversion",
    "-fno-strict-aliasing",
};

/// Narrow ARM SOUP suppressions common to miniz / stb C/C++ compiles
/// (`_ra8_soup_wno_common` in `cmake/ra8_app/sources.cmake`).
pub const soup_wno_common = [_][]const u8{
    "-Wno-cast-qual",
    "-Wno-cast-align",
    "-Wno-double-promotion",
    "-Wno-unused-parameter",
    "-Wno-type-limits",
    "-Wno-duplicated-branches",
    "-Wno-missing-declarations",
    "-Wno-conversion",
    "-Wno-sign-conversion",
    "-Wno-stack-usage",
};

/// C-only ARM SOUP suppressions (`_ra8_soup_wno_c` in `cmake/ra8_app/sources.cmake`).
pub const soup_wno_c = [_][]const u8{
    "-Wno-bad-function-cast",
    "-Wno-missing-prototypes",
};

pub const soup_c_arm_flags = soup_wno_common ++ soup_wno_c ++ [_][]const u8{"-fno-strict-aliasing"};

pub const stbtt_arm_flags = soup_c_arm_flags ++ [_][]const u8{
    "-include",
    "apps/shared_libs/reflow/inc/ra8_stbtt_alloc.h",
    "-DSTBTT_malloc(x,u)=ra8_stbtt_malloc(x)",
    "-DSTBTT_free(x,u)=ra8_stbtt_free(x)",
};

pub const xz_arm_flags = [_][]const u8{
    "-Wno-conversion",
    "-fno-strict-aliasing",
};

pub const miniz_common_defines = [_][]const u8{
    "-DMINIZ_NO_STDIO",
    "-DMINIZ_NO_TIME",
    "-DMINIZ_NO_MALLOC",
};

pub const miniz_bare_defines = miniz_common_defines ++ [_][]const u8{
    "-DMINIZ_NO_ARCHIVE_APIS",
};

pub const webp_common_flags = [_][]const u8{
    "-Wno-conversion",
    "-Wno-cast-align",
    "-Wno-cast-qual",
    "-Wno-double-promotion",
    "-Wno-bad-function-cast",
    "-Wno-redundant-decls",
    "-fno-strict-aliasing",
    "-DRA8_WEBP_USE_ARENA",
};

pub const webp_arm_gnu_flags = webp_common_flags ++ [_][]const u8{
    "-DNDEBUG",
    "-Wno-stack-usage",
};

/// Decode-only libwebp subset (`cmake/ra8_webp_vendor.cmake`, 63 TUs).
pub const webp_vendor_sources = [_][]const u8{
    "dec/alpha_dec.c",
    "dec/buffer_dec.c",
    "dec/frame_dec.c",
    "dec/idec_dec.c",
    "dec/io_dec.c",
    "dec/quant_dec.c",
    "dec/tree_dec.c",
    "dec/vp8_dec.c",
    "dec/vp8l_dec.c",
    "dec/webp_dec.c",
    "dsp/alpha_processing.c",
    "dsp/alpha_processing_mips_dsp_r2.c",
    "dsp/alpha_processing_neon.c",
    "dsp/alpha_processing_sse2.c",
    "dsp/alpha_processing_sse41.c",
    "dsp/cpu.c",
    "dsp/dec.c",
    "dsp/dec_clip_tables.c",
    "dsp/dec_mips32.c",
    "dsp/dec_mips_dsp_r2.c",
    "dsp/dec_msa.c",
    "dsp/dec_neon.c",
    "dsp/dec_sse2.c",
    "dsp/dec_sse41.c",
    "dsp/filters.c",
    "dsp/filters_mips_dsp_r2.c",
    "dsp/filters_msa.c",
    "dsp/filters_neon.c",
    "dsp/filters_sse2.c",
    "dsp/lossless.c",
    "dsp/lossless_mips_dsp_r2.c",
    "dsp/lossless_msa.c",
    "dsp/lossless_neon.c",
    "dsp/lossless_sse2.c",
    "dsp/lossless_sse41.c",
    "dsp/rescaler.c",
    "dsp/rescaler_mips32.c",
    "dsp/rescaler_mips_dsp_r2.c",
    "dsp/rescaler_msa.c",
    "dsp/rescaler_neon.c",
    "dsp/rescaler_sse2.c",
    "dsp/upsampling.c",
    "dsp/upsampling_mips_dsp_r2.c",
    "dsp/upsampling_msa.c",
    "dsp/upsampling_neon.c",
    "dsp/upsampling_sse2.c",
    "dsp/upsampling_sse41.c",
    "dsp/yuv.c",
    "dsp/yuv_mips32.c",
    "dsp/yuv_mips_dsp_r2.c",
    "dsp/yuv_neon.c",
    "dsp/yuv_sse2.c",
    "dsp/yuv_sse41.c",
    "utils/bit_reader_utils.c",
    "utils/color_cache_utils.c",
    "utils/filters_utils.c",
    "utils/huffman_utils.c",
    "utils/palette.c",
    "utils/quant_levels_dec_utils.c",
    "utils/random_utils.c",
    "utils/rescaler_utils.c",
    "utils/thread_utils.c",
    "utils/utils.c",
};

/// Vendored LiteHTML C++17 translation units (`SOURCE_LITEHTML` in `litehtml/CMakeLists.txt`).
pub const litehtml_cpp_sources = [_][]const u8{
    "src/codepoint.cpp",
    "src/css_length.cpp",
    "src/css_selector.cpp",
    "src/css_tokenizer.cpp",
    "src/css_parser.cpp",
    "src/document.cpp",
    "src/document_container.cpp",
    "src/el_anchor.cpp",
    "src/el_base.cpp",
    "src/el_before_after.cpp",
    "src/el_body.cpp",
    "src/el_break.cpp",
    "src/el_cdata.cpp",
    "src/el_comment.cpp",
    "src/el_div.cpp",
    "src/element.cpp",
    "src/el_font.cpp",
    "src/el_image.cpp",
    "src/el_link.cpp",
    "src/el_para.cpp",
    "src/el_script.cpp",
    "src/el_space.cpp",
    "src/el_style.cpp",
    "src/el_table.cpp",
    "src/el_td.cpp",
    "src/el_text.cpp",
    "src/el_title.cpp",
    "src/el_tr.cpp",
    "src/encodings.cpp",
    "src/html.cpp",
    "src/html_tag.cpp",
    "src/html_microsyntaxes.cpp",
    "src/iterators.cpp",
    "src/media_query.cpp",
    "src/style.cpp",
    "src/stylesheet.cpp",
    "src/table.cpp",
    "src/tstring_view.cpp",
    "src/url.cpp",
    "src/url_path.cpp",
    "src/utf8_strings.cpp",
    "src/web_color.cpp",
    "src/num_cvt.cpp",
    "src/strtod.cpp",
    "src/string_id.cpp",
    "src/css_properties.cpp",
    "src/line_box.cpp",
    "src/css_borders.cpp",
    "src/render_item.cpp",
    "src/render_block_context.cpp",
    "src/render_block.cpp",
    "src/render_inline_context.cpp",
    "src/render_table.cpp",
    "src/render_flex.cpp",
    "src/render_image.cpp",
    "src/formatting_context.cpp",
    "src/flex_item.cpp",
    "src/flex_line.cpp",
    "src/background.cpp",
    "src/gradient.cpp",
};

/// Measured LiteHTML C++17 flags (`litehtml/CMakeLists.txt` + `tests/cmake/library_sources.cmake:249`).
pub const litehtml_cxx_flags = [_][]const u8{
    "-std=c++17",
    "-Wall",
    "-Wextra",
    "-Wpedantic",
    "-Wfloat-conversion",
    "-Wno-deprecated-declarations",
};

/// Vendored Gumbo C99 parser units (`SOURCE_GUMBO` in `gumbo/CMakeLists.txt`).
pub const gumbo_c_sources = [_][]const u8{
    "attribute.c",
    "char_ref.c",
    "error.c",
    "parser.c",
    "string_buffer.c",
    "string_piece.c",
    "tag.c",
    "tokenizer.c",
    "utf8.c",
    "util.c",
    "vector.c",
};

/// Measured Gumbo flags (`tests/cmake/library_sources.cmake:261-266`): zero `-Wno-*`.
pub const gumbo_c_flags = [_][]const u8{"-std=c99"};

pub const litehtml_system_include_dirs = [_][]const u8{
    "apps/shared_libs/third_party/litehtml/src",
    "apps/shared_libs/third_party/litehtml/include",
    "apps/shared_libs/third_party/litehtml/src/gumbo/include",
};

pub fn addLitehtmlSuite(
    b: *std.Build,
    step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) void {
    const gumbo_mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    gumbo_mod.addIncludePath(b.path("apps/shared_libs/third_party/litehtml/src/gumbo/include/gumbo"));
    gumbo_mod.addSystemIncludePath(b.path("apps/shared_libs/third_party/litehtml/src/gumbo/include"));
    gumbo_mod.addCSourceFiles(.{
        .root = b.path("apps/shared_libs/third_party/litehtml/src/gumbo"),
        .files = &gumbo_c_sources,
        .flags = &gumbo_c_flags,
    });
    const gumbo_lib = b.addLibrary(.{ .name = "gumbo", .linkage = .static, .root_module = gumbo_mod });

    const lh_mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .link_libcpp = true,
        .sanitize_c = .off,
    });
    lh_mod.addIncludePath(b.path("apps/shared_libs/third_party/litehtml/include/litehtml"));
    for (litehtml_system_include_dirs) |inc| lh_mod.addSystemIncludePath(b.path(inc));
    lh_mod.addCSourceFiles(.{
        .root = b.path("apps/shared_libs/third_party/litehtml"),
        .files = &litehtml_cpp_sources,
        .flags = &litehtml_cxx_flags,
    });
    const lh_lib = b.addLibrary(.{ .name = "litehtml", .linkage = .static, .root_module = lh_mod });

    const mod = b.createModule(.{
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .link_libcpp = true,
        .sanitize_c = .off,
    });
    for ([_][]const u8{
        "libs/ra8_core/inc",
        "libs/ra8_gfx/inc",
        "libs/ra8_imgdec/inc",
        "libs/ra8_jpeg/inc",
        "libs/ra8_mem/inc",
        "apps/shared_libs/reflow/inc",
        "apps/shared_libs/third_party/stb",
        "tests/support/inc",
        "tests/mocks/inc",
    }) |inc| mod.addIncludePath(b.path(inc));
    for (litehtml_system_include_dirs) |inc| mod.addSystemIncludePath(b.path(inc));
    mod.addCSourceFiles(.{
        .root = b.path("apps/shared_libs/reflow"),
        .files = &.{ "v2/src/reflow_v2.cpp", "tests/src/test_reflow_v2.cpp" },
        .flags = &.{ "-std=c++17", "-DRA8_OFF_TARGET", "-DUNIT_TEST", "-Wall", "-Wextra" },
    });
    const exe = b.addExecutable(.{ .name = "cxx_suite_reflow_v2", .root_module = mod });
    exe.root_module.linkLibrary(lh_lib);
    exe.root_module.linkLibrary(gumbo_lib);
    const run_v2 = b.addRunArtifact(exe);
    run_v2.expectExitCode(0);
    step.dependOn(&run_v2.step);
}

pub fn addSuite(
    b: *std.Build,
    step: *std.Build.Step,
    target: std.Build.ResolvedTarget,
    optimize: std.lang.OptimizeMode,
) void {
    const unarch_dep = b.dependency("unarch", .{
        .target = target,
        .optimize = optimize,
    });
    const hdr = b.addWriteFiles().add("soup_unarch_xz_c.h",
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
    );
    const translator: Translator = .init(b.dependency("translate_c", .{}), .{
        .c_source_file = hdr,
        .target = target,
        .optimize = optimize,
        .link_libc = true,
        .default_init = true,
    });
    translator.defineCMacro("RA8_OFF_TARGET", "1");
    translator.defineCMacro("UNIT_TEST", "1");
    translator.defineCMacro("static_assert", "_Static_assert");
    translator.defineCMacro("alignas", "_Alignas");
    translator.defineCMacro("alignof", "_Alignof");
    translator.defineCMacro("nullptr", "((void*)0)");
    for (include_paths) |inc| translator.addIncludePath(b.path(inc));
    translator.addIncludePath(b.path("apps/shared_libs/unarch/src"));

    const module = b.createModule(.{
        .root_source_file = b.path(slice.zig_suite_path),
        .target = target,
        .optimize = optimize,
        .link_libc = true,
    });
    module.addImport("c", translator.mod);
    module.addIncludePath(b.path("apps/shared_libs/unarch/tests/inc"));
    module.addIncludePath(b.path("tests/support/inc"));
    module.addIncludePath(b.path("tests/fixtures/inc"));
    module.addIncludePath(b.path("tests/mocks/inc"));

    const xz_fixture_obj = b.addObject(.{
        .name = "unarch_xz_fixture",
        .root_module = b.createModule(.{
            .root_source_file = b.path("apps/shared_libs/unarch/tests/unarch_xz_fixture.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    module.addObject(xz_fixture_obj);

    const suite = b.addTest(.{
        .name = "zig_suite_unarch_xz",
        .root_module = module,
    });
    // The bounded XZ wrapper itself is the unarch_xz archive now (RA8FW-1205:
    // unarch_xz.c is deleted and the wrapper port lives in unarch_xz_abi.zig).
    // It drives the owned vendored xz_embedded decoder archive and calls
    // unarch_xz_pool_install/reset (RA8FW-1204) and unarch_io (unarch_io_abi.zig).
    suite.root_module.linkLibrary(unarch_dep.artifact("unarch_xz"));
    suite.root_module.linkLibrary(unarch_dep.artifact("xz_embedded"));
    suite.root_module.linkLibrary(unarch_dep.artifact("unarch_xz_pool"));
    suite.root_module.linkLibrary(unarch_dep.artifact("unarch_io"));
    suite.root_module.linkLibrary(b.dependency("ra8_imgdec", .{ .target = target, .optimize = optimize }).artifact("ra8_imgdec"));
    const core_artifact_name: []const u8 =
        if (target.result.os.tag == .freestanding) "ra8_core" else "ra8_core_zig";
    suite.root_module.linkLibrary(b.dependency("ra8_core", .{ .target = target, .optimize = optimize }).artifact(core_artifact_name));
    suite.root_module.linkLibrary(b.dependency("ra8_arch", .{ .target = target, .optimize = optimize }).artifact("ra8_arch"));
    suite.root_module.linkLibrary(b.dependency("ra8_mem", .{ .target = target, .optimize = optimize }).artifact("ra8_mem"));

    const run_suite = b.addRunArtifact(suite);
    step.dependOn(&run_suite.step);

    for ([_][]const u8{ "webp", "compress", "reflow" }) |pkg_name| {
        const dep = b.dependency(pkg_name, .{ .target = target, .optimize = optimize });
        step.dependOn(&dep.builder.top_level_steps.get("test").?.step);
    }
    addLitehtmlSuite(b, step, target, optimize);
}


pub fn addParityTests(
    b: *std.Build,
    zig_test_step: *std.Build.Step,
    build_graph_mod: *std.Build.Module,
) void {
    const mod = b.createModule(.{
        .root_source_file = b.path("tests/zig_build_graph/vendored_soup_test.zig"),
        .target = b.graph.host,
    });
    mod.addImport("build_graph", build_graph_mod);
    const sources = [_]struct { name: []const u8, path: []const u8 }{
        .{ .name = "cmake_webp_vendor", .path = "cmake/ra8_webp_vendor.cmake" },
        .{ .name = "zig_webp_build", .path = "apps/shared_libs/webp/build.zig" },
        .{ .name = "cmake_app_sources", .path = "cmake/ra8_app/sources.cmake" },
        .{ .name = "cmake_app_vendored", .path = "cmake/ra8_app/vendored.cmake" },
        .{ .name = "cmake_shared_libs", .path = "cmake/ra8_shared_libs.cmake" },
        .{ .name = "cmake_shared_libs_list", .path = "cmake/shared_libs/CMakeLists.txt" },
        .{ .name = "cmake_litehtml", .path = "apps/shared_libs/third_party/litehtml/CMakeLists.txt" },
        .{ .name = "cmake_gumbo", .path = "apps/shared_libs/third_party/litehtml/src/gumbo/CMakeLists.txt" },
        .{ .name = "cmake_tests_lib_srcs", .path = "tests/cmake/library_sources.cmake" },
    };
    for (sources) |src| {
        mod.addAnonymousImport(src.name, .{ .root_source_file = b.path(src.path) });
    }
    zig_test_step.dependOn(&b.addRunArtifact(b.addTest(.{ .root_module = mod })).step);
}
