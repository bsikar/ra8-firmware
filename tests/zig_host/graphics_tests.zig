// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig `graphics` test suites ported from C (`RA8FW-1569`).

const std = @import("std");
const repo = @import("repo.zig");
const workspace = @import("../zig_build_graph/workspace/all.zig");
const special = @import("special_tests.zig");

const SuiteSpec = struct {
    name: []const u8,
    root_source: []const u8,
};

const specs = [_]SuiteSpec{
    .{ .name = "test_longstrip", .root_source = "graphics/tests/longstrip_test.zig" },
    .{ .name = "test_longstrip_drw_parity", .root_source = "graphics/tests/longstrip_drw_parity_test.zig" },
    .{ .name = "test_ra8_display_pal", .root_source = "graphics/tests/ra8_display_pal_test.zig" },
    .{ .name = "test_ra8_display_pal_gfx", .root_source = "graphics/tests/ra8_display_pal_gfx_test.zig" },
    .{ .name = "test_ra8_gfx_dither", .root_source = "graphics/tests/ra8_gfx_dither_test.zig" },
    .{ .name = "test_ra8_gfx_tone", .root_source = "graphics/tests/ra8_gfx_tone_test.zig" },
    .{ .name = "test_ra8_glyph_atlas", .root_source = "graphics/tests/ra8_glyph_atlas_test.zig" },
    .{ .name = "test_ra8_img_arena_cov", .root_source = "graphics/tests/ra8_img_arena_cov_test.zig" },
    .{ .name = "test_ra8_img_arena_mcdc", .root_source = "graphics/tests/ra8_img_arena_mcdc_test.zig" },
    .{ .name = "test_ra8_img_imgdec", .root_source = "graphics/tests/ra8_img_imgdec_test.zig" },
    .{ .name = "test_ra8_jpeg_imgdec", .root_source = "graphics/tests/ra8_jpeg_imgdec_test.zig" },
    .{ .name = "test_ra8_jpeg_sw", .root_source = "graphics/tests/ra8_jpeg_sw_test.zig" },
    .{ .name = "test_ra8_jpeg_sw_concurrency_contract", .root_source = "graphics/tests/ra8_jpeg_sw_concurrency_contract_test.zig" },
    .{ .name = "test_ra8_jpeg_sw_cov", .root_source = "graphics/tests/ra8_jpeg_sw_cov_test.zig" },
    .{ .name = "test_ra8_jpeg_sw_decode_cov", .root_source = "graphics/tests/ra8_jpeg_sw_decode_cov_test.zig" },
    .{ .name = "test_ra8_jpeg_sw_hdr_mcdc", .root_source = "graphics/tests/ra8_jpeg_sw_hdr_mcdc_test.zig" },
    .{ .name = "test_ra8_jpeg_sw_parity", .root_source = "graphics/tests/ra8_jpeg_sw_parity_test.zig" },
    .{ .name = "test_ra8_jpeg_sw_seg_mcdc", .root_source = "graphics/tests/ra8_jpeg_sw_seg_mcdc_test.zig" },
    .{ .name = "test_ra8_jpeg_sw_stream", .root_source = "graphics/tests/ra8_jpeg_sw_stream_test.zig" },
    .{ .name = "test_ra8_stbtt_guard", .root_source = "graphics/tests/ra8_stbtt_guard_test.zig" },
    .{ .name = "test_ra8_tile_cache", .root_source = "graphics/tests/ra8_tile_cache_test.zig" },
    .{ .name = "test_ra8_touch", .root_source = "graphics/tests/ra8_touch_test.zig" },
    .{ .name = "test_ra8_touch_decode", .root_source = "graphics/tests/ra8_touch_decode_test.zig" },
    .{ .name = "test_ra8_vin_capture", .root_source = "graphics/tests/ra8_vin_capture_test.zig" },
    .{ .name = "test_ra8_vin_config", .root_source = "graphics/tests/ra8_vin_config_test.zig" },
    .{ .name = "test_ra8_vin_mcdc", .root_source = "graphics/tests/ra8_vin_mcdc_test.zig" },
    .{ .name = "test_ra8_webp", .root_source = "graphics/tests/ra8_webp_test.zig" },
    .{ .name = "test_ra8_webp_imgdec", .root_source = "graphics/tests/ra8_webp_imgdec_test.zig" },
};

pub fn wireGraphicsSuites(b: *std.Build, ctx: special.SpecialContext) usize {
    var wanted_any = false;
    for (specs) |spec| {
        if (special.matchesAnySuite(ctx, spec.name, &.{"graphics"})) {
            wanted_any = true;
            break;
        }
    }
    if (!wanted_any) return 0;

    const ra8_regs_mod = workspace.dependency(b, "ra8_hal", .{}).module("ra8_regs");
    const host_common_api_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/host_common_api.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });
    host_common_api_mod.addImport("fw_core", ctx.bundle.zig_archives.fw_core_mod);
    host_common_api_mod.addImport("ra8_regs", ra8_regs_mod);

    const graphics_api_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/graphics_api.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });
    graphics_api_mod.addImport("host_common_api", host_common_api_mod);
    graphics_api_mod.addImport("ra8_regs", ra8_regs_mod);
    graphics_api_mod.addImport("fw_epub", ctx.bundle.zig_archives.epub_mod);
    graphics_api_mod.addImport("fw_reflow", ctx.bundle.zig_archives.reflow_mod);

    const hal_ext_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/ra8_hal_ext.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });

    var count: usize = 0;

    for (specs) |spec| {
        if (!special.matchesAnySuite(ctx, spec.name, &.{"graphics"})) continue;

        const test_mod = b.createModule(.{
            .root_source_file = repo.path(b, spec.root_source),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        test_mod.addImport("graphics_api", graphics_api_mod);
        test_mod.addImport("ra8_io", ctx.bundle.zig_archives.ra8_io.root_module);
        test_mod.addImport("ra8_hal_ext", hal_ext_mod);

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
