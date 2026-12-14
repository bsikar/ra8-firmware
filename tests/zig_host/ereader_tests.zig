// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig-native host unit tests ported from `apps/board/stand_alone/ereader/tests/src/`.
//! Matches the `-Dsuite=apps` / `-Dsuite=board_ereader` / `-Dfilter=...` contract.

const std = @import("std");
const paths = @import("paths.zig");
const special = @import("special_tests.zig");
const Translator = @import("translate_c").Translator;

const ZigImportSpec = struct {
    name: []const u8,
    path: []const u8,
    needs_er_types: bool = false,
};

const SuiteSpec = struct {
    name: []const u8,
    root_source_file: []const u8,
    header_source: []const u8 = "",
    zig_imports: []const ZigImportSpec = &.{},
    needs_er_types: bool = false,
    extra_sources: []const []const u8 = &.{},
    extra_include_dirs: []const []const u8 = &.{},
};

const common_suites = [_]SuiteSpec{
    .{
        .name = "test_ereader_pageturn",
        .root_source_file = "../apps/board/stand_alone/ereader/tests/ereader_pageturn_test.zig",
        .zig_imports = &.{
            .{ .name = "er_pageturn", .path = "../examples/ek_ra8d2/hw_validated/hil/ereader_ui/src/er_pageturn.zig" },
        },
    },
    .{
        .name = "test_ereader_panel",
        .root_source_file = "../apps/board/stand_alone/ereader/tests/ereader_panel_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_display_pal.h"
        \\#include "ra8_display_pal_internal.h"
        \\#include "ra8_display_pal_policy.h"
        \\#include "ra8_err.h"
        \\
        ,
        .needs_er_types = true,
        .zig_imports = &.{
            .{ .name = "er_panel", .path = "../apps/board/stand_alone/ereader/src/er_panel.zig", .needs_er_types = true },
        },
    },
    .{
        .name = "test_ereader_lowpower",
        .root_source_file = "../apps/board/stand_alone/ereader/tests/ereader_lowpower_test.zig",
        .needs_er_types = true,
        .zig_imports = &.{
            .{ .name = "er_lowpower", .path = "../apps/board/stand_alone/ereader/src/er_lowpower.zig", .needs_er_types = true },
        },
    },
    .{
        .name = "test_ereader_render_accel",
        .root_source_file = "../apps/board/stand_alone/ereader/tests/ereader_render_accel_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_drw.h"
        \\#include "ra8_err.h"
        \\#include "ra8_gfx.h"
        \\#include "ra8_gfx_accel.h"
        \\
        ,
        .needs_er_types = true,
        .zig_imports = &.{
            .{ .name = "er_render_accel", .path = "../apps/board/stand_alone/ereader/src/er_render_accel.zig", .needs_er_types = true },
        },
    },
    .{
        .name = "test_ereader_shelf_geometry",
        .root_source_file = "../apps/board/stand_alone/ereader/tests/ereader_shelf_geometry_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_box.h"
        \\#include "ra8_err.h"
        \\#include "ra8_gfx.h"
        \\#include "ra8_ui.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_shelf_classify",
        .root_source_file = "../apps/board/stand_alone/ereader/tests/ra8_shelf_classify_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_log.h"
        \\
        ,
        .zig_imports = &.{
            .{ .name = "sh_classify", .path = "../examples/ek_ra8d2/hil_needs_revalidation/ereader_shelf/src/sh_classify.zig" },
        },
    },
    .{
        .name = "test_app_ereader_shelf_comic",
        .root_source_file = "../apps/board/stand_alone/ereader/tests/app_ereader_shelf_comic_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "comic.h"
        \\#include "ra8_err.h"
        \\#include "ra8_gfx.h"
        \\#include "reflow_image.h"
        \\
        ,
        .zig_imports = &.{
            .{ .name = "sh_comic_fixture", .path = "../examples/ek_ra8d2/hil_needs_revalidation/ereader_shelf/src/sh_comic_fixture.zig" },
        },
    },
    .{
        .name = "test_app_ereader_zoom",
        .root_source_file = "../apps/board/stand_alone/ereader/tests/app_ereader_zoom_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_gfx.h"
        \\#include "ra8_tile_cache.h"
        \\#include "ra8_ui.h"
        \\#include "zoom.h"
        \\
        ,
        .zig_imports = &.{
            .{ .name = "ez_scene", .path = "../examples/ek_ra8d2/hw_pending/ereader_zoom/src/ez_scene.zig" },
        },
    },
    .{
        .name = "test_ra8_manga_stream",
        .root_source_file = "../apps/board/stand_alone/ereader/tests/ra8_manga_stream_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "jof.h"
        \\#include "ra8_err.h"
        \\#include "ra8_keycache.h"
        \\#include "ra8_tile_cache.h"
        \\#include "ra8_vmem.h"
        \\#include "ra8_vmem_stream.h"
        \\#include "ra8_vsource.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_manga_stream_policy",
        .root_source_file = "../apps/board/stand_alone/ereader/tests/ra8_manga_stream_policy_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "jof.h"
        \\#include "ra8_err.h"
        \\#include "ra8_keycache.h"
        \\#include "ra8_tile_cache.h"
        \\#include "ra8_vmem.h"
        \\#include "ra8_vmem_stream.h"
        \\#include "ra8_vsource.h"
        \\
        ,
    },
    .{
        .name = "test_app_ereader_manga",
        .root_source_file = "../apps/board/stand_alone/ereader/tests/app_ereader_manga_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "jof.h"
        \\#include "jof_produce.h"
        \\extern const uint8_t k_mg_png[];
        \\extern const uint32_t k_mg_png_len;
        \\#include "ra8_err.h"
        \\#include "ra8_gfx.h"
        \\#include "ra8_log.h"
        \\#include "ra8_tile_cache.h"
        \\
        ,
        .zig_imports = &.{
            .{ .name = "mg_reader", .path = "../examples/ek_ra8d2/hw_pending/ereader_manga/src/mg_reader.zig" },
        },
        .extra_sources = &.{
            "../examples/ek_ra8d2/hw_pending/ereader_manga/src/mg_translate.zig",
        },
    },
    .{
        .name = "test_app_ereader_manga_translate",
        .root_source_file = "../apps/board/stand_alone/ereader/tests/app_ereader_manga_translate_test.zig",
        .header_source =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "jof.h"
        \\#include "jof_produce.h"
        \\extern const uint8_t k_mg_png[];
        \\extern const uint32_t k_mg_png_len;
        \\#include "ra8_err.h"
        \\#include "ra8_gfx.h"
        \\#include "ra8_log.h"
        \\#include "ra8_tile_cache.h"
        \\#include "ra8_translate.h"
        \\#include "ra8_translate_job.h"
        \\
        ,
        .zig_imports = &.{
            .{ .name = "mg_reader", .path = "../examples/ek_ra8d2/hw_pending/ereader_manga/src/mg_reader.zig" },
            .{ .name = "mg_translate", .path = "../examples/ek_ra8d2/hw_pending/ereader_manga/src/mg_translate.zig" },
            .{ .name = "mg_translate_fixture", .path = "../examples/ek_ra8d2/hw_pending/ereader_manga/src/mg_translate_fixture.zig" },
        },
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

pub fn wireEreaderTests(b: *std.Build, ctx: special.SpecialContext) usize {
    var count: usize = 0;
    const wf = b.addWriteFiles();
    const er_types_mod = b.createModule(.{
        .root_source_file = b.path("../apps/board/stand_alone/ereader/src/er_types.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });

    for (common_suites) |spec| {
        if (!special.matchesAnySuite(ctx, spec.name, &.{ "apps", "board_ereader" })) continue;

        const mod = b.createModule(.{
            .root_source_file = b.path(spec.root_source_file),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });

        if (spec.header_source.len > 0) {
            const hdr_name = b.fmt("{s}_c.h", .{spec.name});
            const hdr = wf.add(hdr_name, spec.header_source);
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
            addCommonTranslatorIncludes(b, translator, ctx.bundle.c6proto);
            mod.addImport("c", translator.mod);
        }

        if (spec.needs_er_types) {
            mod.addImport("er_types", er_types_mod);
        }
        for (spec.zig_imports) |imp| {
            const zmod = b.createModule(.{
                .root_source_file = b.path(imp.path),
                .target = ctx.target,
                .optimize = ctx.c_optimize,
                .link_libc = true,
            });
            if (imp.needs_er_types) zmod.addImport("er_types", er_types_mod);
            mod.addImport(imp.name, zmod);
        }

        for (spec.extra_include_dirs) |inc| mod.addIncludePath(b.path(inc));
        paths.addCommonIncludes(b, mod, ctx.bundle.c6proto);
        for (spec.extra_sources) |src| {
            if (std.mem.endsWith(u8, src, ".zig")) {
                const zmod = b.createModule(.{
                    .root_source_file = b.path(src),
                    .target = ctx.target,
                    .optimize = ctx.c_optimize,
                    .link_libc = true,
                });
                zmod.addImport("er_types", er_types_mod);
                const zobj = b.addObject(.{
                    .name = b.fmt("ereader_zig_{s}", .{std.fs.path.stem(src)}),
                    .root_module = zmod,
                    .use_llvm = true,
                });
                mod.addObject(zobj);
            } else {
                mod.addCSourceFile(.{ .file = b.path(src), .flags = &paths.unit_test_c_flags });
            }
        }

        const exe = b.addTest(.{ .name = spec.name, .root_module = mod });
        exe.use_llvm = true;
        exe.use_lld = true;
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, "board_ereader", spec.name);
        count += 1;
    }

    return count;
}
