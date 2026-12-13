// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig `graphics` test suites ported from C (`RA8FW-1569`).

const std = @import("std");
const Translator = @import("translate_c").Translator;
const paths = @import("paths.zig");
const special = @import("special_tests.zig");

const SuiteSpec = struct {
    name: []const u8,
    root_source: []const u8,
    headers: []const u8,
    extra_include_dirs: []const []const u8 = &.{},
};

const specs = [_]SuiteSpec{
    .{
        .name = "test_longstrip",
        .root_source = "graphics/tests/longstrip_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "jof.h"
        \\#include "longstrip.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_tile_cache.h"
        \\
        ,
    },
    .{
        .name = "test_longstrip_drw_parity",
        .root_source = "graphics/tests/longstrip_drw_parity_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "jof.h"
        \\#include "longstrip.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_board_memmap.h"
        \\#include "ra8_drw.h"
        \\#include "ra8_drw_mve.h"
        \\#include "ra8_drw_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_tile_cache.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_display_pal",
        .root_source = "graphics/tests/ra8_display_pal_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_display_pal.h"
        \\#include "ra8_display_pal_eink.h"
        \\#include "ra8_display_pal_internal.h"
        \\#include "ra8_display_pal_lcd.h"
        \\#include "ra8_display_pal_policy.h"
        \\#include "ra8_epaper.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_io_spi_bus.h"
        \\#include "ra8_io_spi_bus_spi_b.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_panel_timing.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_spi.h"
        \\#include "ra8_spi_bus_ops.h"
        \\#include "ra8_spi_regs.h"
        \\
        ,
        .extra_include_dirs = &.{"../libs/ra8_display_pal/src"},
    },
    .{
        .name = "test_ra8_display_pal_gfx",
        .root_source = "graphics/tests/ra8_display_pal_gfx_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_display_pal.h"
        \\#include "ra8_display_pal_gfx.h"
        \\#include "ra8_display_pal_lcd.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_gfx.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_panel_timing.h"
        \\#include "ra8_pin_validator.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_gfx_dither",
        .root_source = "graphics/tests/ra8_gfx_dither_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_gfx.h"
        \\#include "ra8_gfx_dither.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_gfx_tone",
        .root_source = "graphics/tests/ra8_gfx_tone_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_gfx.h"
        \\#include "ra8_gfx_dither.h"
        \\#include "ra8_gfx_tone.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_glyph_atlas",
        .root_source = "graphics/tests/ra8_glyph_atlas_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_glyph_atlas.h"
        \\#include "ra8_log.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_img_arena_cov",
        .root_source = "graphics/tests/ra8_img_arena_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_img_arena.h"
        \\#include "ra8_imgdec_scratch.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_img_arena_mcdc",
        .root_source = "graphics/tests/ra8_img_arena_mcdc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_img_arena.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_img_imgdec",
        .root_source = "graphics/tests/ra8_img_imgdec_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_img_arena.h"
        \\#include "ra8_img_imgdec.h"
        \\#include "ra8_imgdec.h"
        \\#include "ra8_imgdec_backend.h"
        \\#include "reflow_image.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_jpeg_imgdec",
        .root_source = "graphics/tests/ra8_jpeg_imgdec_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_imgdec.h"
        \\#include "ra8_imgdec_backend.h"
        \\#include "ra8_jpeg_imgdec.h"
        \\#include "ra8_jpeg_sw.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_jpeg_sw",
        .root_source = "graphics/tests/ra8_jpeg_sw_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_jpeg_sw.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_jpeg_sw_concurrency_contract",
        .root_source = "graphics/tests/ra8_jpeg_sw_concurrency_contract_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_jpeg_sw.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_jpeg_sw_cov",
        .root_source = "graphics/tests/ra8_jpeg_sw_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_jpeg_sw.h"
        \\#include "ra8_jpeg_sw_internal.h"
        \\
        ,
        .extra_include_dirs = &.{"../libs/ra8_jpeg/src"},
    },
    .{
        .name = "test_ra8_jpeg_sw_decode_cov",
        .root_source = "graphics/tests/ra8_jpeg_sw_decode_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_jpeg_sw.h"
        \\#include "ra8_jpeg_sw_decode_cov_fixture.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_jpeg_sw_hdr_mcdc",
        .root_source = "graphics/tests/ra8_jpeg_sw_hdr_mcdc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_jpeg_sw.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_jpeg_sw_parity",
        .root_source = "graphics/tests/ra8_jpeg_sw_parity_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_jpeg_sw.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_jpeg_sw_seg_mcdc",
        .root_source = "graphics/tests/ra8_jpeg_sw_seg_mcdc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_jpeg_sw.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_jpeg_sw_stream",
        .root_source = "graphics/tests/ra8_jpeg_sw_stream_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_jpeg_sw.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_stbtt_guard",
        .root_source = "graphics/tests/ra8_stbtt_guard_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "epub.h"
        \\extern const uint8_t  k_fixture_ahem[];
        \\extern const uint32_t k_fixture_ahem_len;
        \\#include "ra8_err.h"
        \\#include "ra8_stbtt_guard.h"
        \\#include "reflow.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_tile_cache",
        .root_source = "graphics/tests/ra8_tile_cache_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_log.h"
        \\#include "ra8_tile_cache.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_touch",
        .root_source = "graphics/tests/ra8_touch_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_i2c_bus_ops.h"
        \\#include "ra8_i3c.h"
        \\#include "ra8_i3c_i2c.h"
        \\#include "ra8_i3c_i2c_regs.h"
        \\#include "ra8_io_i2c_bus.h"
        \\#include "ra8_io_i2c_bus_i3c_compat.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_touch.h"
        \\#include "ra8_touch_gt911_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_touch_decode",
        .root_source = "graphics/tests/ra8_touch_decode_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_touch.h"
        \\#include "ra8_touch_gt911_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_vin_capture",
        .root_source = "graphics/tests/ra8_vin_capture_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_vin.h"
        \\#include "ra8_vin_regs.h"
        \\#include "vin_test_util.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_vin_config",
        .root_source = "graphics/tests/ra8_vin_config_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_vin.h"
        \\#include "ra8_vin_regs.h"
        \\#include "vin_test_util.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_vin_mcdc",
        .root_source = "graphics/tests/ra8_vin_mcdc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_vin.h"
        \\#include "ra8_vin_regs.h"
        \\#include "vin_test_util.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_webp",
        .root_source = "graphics/tests/ra8_webp_test.zig",
        .headers =
        \\#include <limits.h>
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_webp.h"
        \\#include "ra8_webp_arena.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_webp_imgdec",
        .root_source = "graphics/tests/ra8_webp_imgdec_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_imgdec.h"
        \\#include "ra8_webp.h"
        \\#include "ra8_webp_arena.h"
        \\#include "ra8_webp_imgdec.h"
        \\
        ,
    },
};

fn translateHeaders(
    b: *std.Build,
    ctx: special.SpecialContext,
    translate_c_dep: *std.Build.Dependency,
    spec: SuiteSpec,
    idx: usize,
) *std.Build.Module {
    const wf = b.addWriteFiles();
    const hdr_file = wf.add(b.fmt("gfx_{d}_c_api.h", .{idx}), spec.headers);
    const translator: Translator = .init(translate_c_dep, .{
        .c_source_file = hdr_file,
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = false,
        .default_init = true,
    });
    translator.defineCMacro("RA8_OFF_TARGET", "1");
    translator.defineCMacro("UNIT_TEST", "1");
    translator.defineCMacro("static_assert", "_Static_assert");
    translator.defineCMacro("alignas", "_Alignas");
    translator.defineCMacro("alignof", "_Alignof");
    translator.defineCMacro("nullptr", "((void*)0)");
    for (spec.extra_include_dirs) |dir| translator.addIncludePath(b.path(dir));
    for (paths.test_shared_include_dirs) |dir| translator.addIncludePath(b.path(dir));
    for (paths.common_include_dirs) |dir| translator.addIncludePath(b.path(dir));
    return translator.mod;
}

pub fn wireGraphicsSuites(b: *std.Build, ctx: special.SpecialContext) usize {
    var wanted_any = false;
    for (specs) |spec| {
        if (special.matchesAnySuite(ctx.suite, ctx.filter, spec.name, &.{"graphics"})) {
            wanted_any = true;
            break;
        }
    }
    if (!wanted_any) return 0;

    const translate_c_dep = b.dependency("translate_c", .{});
    var count: usize = 0;

    for (specs, 0..) |spec, idx| {
        if (!special.matchesAnySuite(ctx.suite, ctx.filter, spec.name, &.{"graphics"})) continue;

        const test_mod = b.createModule(.{
            .root_source_file = b.path(spec.root_source),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        test_mod.addImport("c", translateHeaders(b, ctx, translate_c_dep, spec, idx));

        const exe = b.addTest(.{
            .name = spec.name,
            .root_module = test_mod,
            .use_llvm = true,
            .use_lld = true,
        });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, "graphics", spec.name);
        count += 1;
    }
    return count;
}
