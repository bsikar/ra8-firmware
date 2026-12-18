// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig misc test suites (part 2a, pure-Zig compat).

const std = @import("std");
const paths = @import("paths.zig");
const special = @import("special_tests.zig");

pub const MiscSpec = struct {
    name: []const u8,
    root_source: []const u8,
    extra_include_dirs: []const []const u8 = &.{},
    extra_c_sources: []const []const u8 = &.{},
    is_host: bool = false,
};

const specs_a = [_]MiscSpec{
    .{ .name = "test_ra8_embedded_fonts", .root_source = "misc/tests/ra8_embedded_fonts_test.zig" },
    .{ .name = "test_ra8_epaper", .root_source = "misc/tests/ra8_epaper_test.zig" },
    .{ .name = "test_ra8_epaper_pure", .root_source = "misc/tests/ra8_epaper_pure_test.zig" },
    .{ .name = "test_ra8_epaper_waits", .root_source = "misc/tests/ra8_epaper_waits_test.zig" },
    .{ .name = "test_ra8_err", .root_source = "misc/tests/ra8_err_test.zig" },
    .{ .name = "test_ra8_err_to_str", .root_source = "misc/tests/ra8_err_to_str_test.zig" },
    .{ .name = "test_ra8_error_handler", .root_source = "misc/tests/ra8_error_handler_test.zig" },
    .{ .name = "test_ra8_esp_hosted_fmt", .root_source = "misc/tests/ra8_esp_hosted_fmt_test.zig" },
    .{ .name = "test_ra8_esp_hosted_gpio", .root_source = "misc/tests/ra8_esp_hosted_gpio_test.zig" },
    .{ .name = "test_ra8_esp_hosted_log", .root_source = "misc/tests/ra8_esp_hosted_log_test.zig" },
    .{ .name = "test_ra8_esp_hosted_osi", .root_source = "misc/tests/ra8_esp_hosted_osi_test.zig" },
    .{ .name = "test_ra8_esp_hosted_pins", .root_source = "misc/tests/ra8_esp_hosted_pins_test.zig" },
    .{ .name = "test_ra8_esp_hosted_port", .root_source = "misc/tests/ra8_esp_hosted_port_test.zig" },
    .{ .name = "test_ra8_esp_hosted_rtos", .root_source = "misc/tests/ra8_esp_hosted_rtos_test.zig" },
    .{ .name = "test_ra8_esp_hosted_rtos_pool", .root_source = "misc/tests/ra8_esp_hosted_rtos_pool_test.zig" },
    .{ .name = "test_ra8_esp_hosted_spi", .root_source = "misc/tests/ra8_esp_hosted_spi_test.zig" },
    .{ .name = "test_ra8_eth", .root_source = "misc/tests/ra8_eth_test.zig" },
    .{ .name = "test_ra8_eth_coma", .root_source = "misc/tests/ra8_eth_coma_test.zig" },
    .{ .name = "test_ra8_eth_gptp", .root_source = "misc/tests/ra8_eth_gptp_test.zig" },
    .{ .name = "test_ra8_eth_gwca", .root_source = "misc/tests/ra8_eth_gwca_test.zig" },
    .{ .name = "test_ra8_eth_gwca_default_cov", .root_source = "misc/tests/ra8_eth_gwca_default_cov_test.zig" },
    .{ .name = "test_ra8_eth_gwca_queue_cov", .root_source = "misc/tests/ra8_eth_gwca_queue_cov_test.zig" },
    .{ .name = "test_ra8_eth_mfwd", .root_source = "misc/tests/ra8_eth_mfwd_test.zig" },
    .{ .name = "test_ra8_etha", .root_source = "misc/tests/ra8_etha_test.zig" },
    .{ .name = "test_ra8_etha_mcdc", .root_source = "misc/tests/ra8_etha_mcdc_test.zig" },
    .{ .name = "test_ra8_etha_ring_cfg", .root_source = "misc/tests/ra8_etha_ring_cfg_test.zig" },
    .{ .name = "test_ra8_etha_rmac_edge_cases", .root_source = "misc/tests/ra8_etha_rmac_edge_cases_test.zig" },
    .{ .name = "test_ra8_etha_stats_cov", .root_source = "misc/tests/ra8_etha_stats_cov_test.zig" },
    .{ .name = "test_ra8_etha_tas", .root_source = "misc/tests/ra8_etha_tas_test.zig" },
    .{ .name = "test_ra8_exception", .root_source = "misc/tests/ra8_exception_test.zig" },
    .{ .name = "test_ra8_face_select", .root_source = "misc/tests/ra8_face_select_test.zig" },
    .{ .name = "test_ra8_fake_time", .root_source = "misc/tests/ra8_fake_time_test.zig" },
    .{ .name = "test_ra8_fake_world", .root_source = "misc/tests/ra8_fake_world_test.zig" },
};

pub fn wireMiscSpecs(
    b: *std.Build,
    ctx: special.SpecialContext,
    specs: []const MiscSpec,
    group_prefix: []const u8,
) usize {
    _ = group_prefix;
    var wanted_any = false;
    for (specs) |spec| {
        if (special.matchesAnySuite(ctx, spec.name, &.{"misc"})) {
            wanted_any = true;
            break;
        }
    }
    if (!wanted_any) return 0;

    const soc_ra8_mod = b.dependency("soc_ra8", .{}).module("soc_ra8");
    const ra8_io_facade_mod = b.dependency("ra8_io", .{}).module("ra8_io");

    const ui_common_compat_mod = b.createModule(.{
        .root_source_file = b.path("support/zig/ui_common_compat.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });
    ui_common_compat_mod.addImport("fw_core", ctx.bundle.zig_archives.fw_core_mod);
    ui_common_compat_mod.addImport("soc_ra8", soc_ra8_mod);

    const core_compat_mod = b.createModule(.{
        .root_source_file = b.path("support/zig/misc_part2_test_compat.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });
    core_compat_mod.addImport("ui_common_compat", ui_common_compat_mod);
    core_compat_mod.addImport("fw_epub", ctx.bundle.zig_archives.epub_mod);
    core_compat_mod.addImport("fw_reflow", ctx.bundle.zig_archives.reflow_mod);

    const esp_compat_mod = b.createModule(.{
        .root_source_file = b.path("support/zig/misc_part2_esp_compat.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });
    esp_compat_mod.addImport("ui_common_compat", ui_common_compat_mod);
    esp_compat_mod.addImport("ra8_hal", ctx.bundle.zig_archives.ra8_hal_mod);

    const eth_compat_mod = b.createModule(.{
        .root_source_file = b.path("support/zig/misc_part2_eth_compat.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });
    eth_compat_mod.addImport("ui_common_compat", ui_common_compat_mod);
    eth_compat_mod.addImport("soc_ra8", soc_ra8_mod);

    const flash_img_compat_mod = b.createModule(.{
        .root_source_file = b.path("support/zig/misc_part2_flash_img_compat.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });
    flash_img_compat_mod.addImport("ui_common_compat", ui_common_compat_mod);
    flash_img_compat_mod.addImport("fw_mem", ctx.bundle.zig_archives.fw_mem_mod);
    flash_img_compat_mod.addImport("fw_imgdec", ctx.bundle.zig_archives.fw_imgdec_mod);
    flash_img_compat_mod.addImport("ra8_io", ra8_io_facade_mod);

    const periph_compat_mod = b.createModule(.{
        .root_source_file = b.path("support/zig/misc_part2_periph_compat.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });
    periph_compat_mod.addImport("ui_common_compat", ui_common_compat_mod);

    const hal_ext_mod = b.createModule(.{
        .root_source_file = b.path("support/zig/ra8_hal_ext.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });

    var count: usize = 0;
    for (specs) |spec| {
        if (!special.matchesAnySuite(ctx, spec.name, &.{"misc"})) continue;

        const mod = b.createModule(.{
            .root_source_file = b.path(spec.root_source),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("misc_part2_test_compat", core_compat_mod);
        mod.addImport("misc_part2_esp_compat", esp_compat_mod);
        mod.addImport("misc_part2_eth_compat", eth_compat_mod);
        mod.addImport("misc_part2_flash_img_compat", flash_img_compat_mod);
        mod.addImport("misc_part2_periph_compat", periph_compat_mod);
        mod.addImport("ra8_io", ctx.bundle.zig_archives.ra8_io.root_module);
        mod.addImport("soc_ra8", soc_ra8_mod);
        mod.addImport("fw_imgdec", ctx.bundle.zig_archives.fw_imgdec_mod);
        mod.addImport("ra8_hal_ext", hal_ext_mod);

        if (spec.extra_c_sources.len > 0) {
            for (paths.test_shared_include_dirs) |dir| mod.addIncludePath(b.path(dir));
            for (spec.extra_include_dirs) |dir| mod.addIncludePath(b.path(dir));
            paths.addCommonIncludes(b, mod, ctx.bundle.c6proto);

            const c_flags: []const []const u8 = if (spec.is_host)
                &.{ "-std=gnu23", "-DRA8_OFF_TARGET", "-DUNIT_TEST", "-D_GNU_SOURCE", "-Wall", "-Wextra", "-Werror" }
            else
                &paths.unit_test_c_flags;
            for (spec.extra_c_sources) |src| {
                mod.addCSourceFile(.{ .file = b.path(src), .flags = c_flags });
            }
        }

        const exe = b.addTest(.{
            .name = spec.name,
            .root_module = mod,
            .use_llvm = true,
            .use_lld = true,
        });
        if (spec.is_host) exe.root_module.linkLibrary(ctx.bundle.zig_archives.ra8_posix);
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, "misc", spec.name);
        count += 1;
    }
    return count;
}

pub fn wireMiscPart2A(b: *std.Build, ctx: special.SpecialContext) usize {
    return wireMiscSpecs(b, ctx, &specs_a, "misc_p2a");
}
