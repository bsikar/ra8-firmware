// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig misc test suites (part 2a).

const std = @import("std");
const Translator = @import("translate_c").Translator;
const paths = @import("paths.zig");
const special = @import("special_tests.zig");

pub const MiscSpec = struct {
    name: []const u8,
    root_source: []const u8,
    headers: []const u8,
    needs_miniz_patch: bool = false,
    extra_include_dirs: []const []const u8 = &.{},
    extra_c_sources: []const []const u8 = &.{},
    is_host: bool = false,
};

const specs_a = [_]MiscSpec{
    .{
        .name = "test_ra8_embedded_fonts",
        .root_source = "misc/tests/ra8_embedded_fonts_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "epub.h"
        \\extern const uint8_t  k_fixture_ahem[];
        \\extern const uint32_t k_fixture_ahem_len;
        \\#include "miniz.h"
        \\#include "ra8_err.h"
        \\#include "reflow.h"
        \\
        ,
        .needs_miniz_patch = true,
    },
    .{
        .name = "test_ra8_epaper",
        .root_source = "misc/tests/ra8_epaper_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_epaper.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_io_spi_bus.h"
        \\#include "ra8_io_spi_bus_spi_b.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_port_regs.h"
        \\#include "ra8_spi.h"
        \\#include "ra8_spi_bus_ops.h"
        \\#include "ra8_spi_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_epaper_pure",
        .root_source = "misc/tests/ra8_epaper_pure_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_epaper.h"
        \\#include "ra8_err.h"
        \\#include "ra8_spi_bus_ops.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_epaper_waits",
        .root_source = "misc/tests/ra8_epaper_waits_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_epaper.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_io_spi_bus.h"
        \\#include "ra8_io_spi_bus_spi_b.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_port_regs.h"
        \\#include "ra8_spi.h"
        \\#include "ra8_spi_bus_ops.h"
        \\#include "ra8_spi_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_err",
        .root_source = "misc/tests/ra8_err_test.zig",
        .headers =
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_err_to_str",
        .root_source = "misc/tests/ra8_err_to_str_test.zig",
        .headers =
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_error_handler",
        .root_source = "misc/tests/ra8_error_handler_test.zig",
        .headers =
        \\#include <setjmp.h>
        \\#include <signal.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_check.h"
        \\#include "ra8_err.h"
        \\#include "ra8_error_handler.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_esp_hosted_fmt",
        .root_source = "misc/tests/ra8_esp_hosted_fmt_test.zig",
        .headers =
        \\#include <limits.h>
        \\#include <stdarg.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_esp_hosted_fmt_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_esp_hosted_gpio",
        .root_source = "misc/tests/ra8_esp_hosted_gpio_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "esp_hosted_os_abstraction.h"
        \\#include "esp_hosted_power_save.h"
        \\#include "port_esp_hosted_host_config.h"
        \\#include "port_esp_hosted_host_os.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_esp_hosted_gpio_internal.h"
        \\#include "ra8_esp_hosted_pins.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_icu.h"
        \\#include "ra8_icu_regs.h"
        \\#include "ra8_isr.h"
        \\#include "ra8_pin_interface.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\#include "ra8_reset.h"
        \\#include "ra8_reset_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_esp_hosted_log",
        .root_source = "misc/tests/ra8_esp_hosted_log_test.zig",
        .headers =
        \\#include <stdarg.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <string.h>
        \\#include "esp_log.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_esp_hosted_log_internal.h"
        \\#include "ra8_esp_hosted_port.h"
        \\#include "ra8_log.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_esp_hosted_osi",
        .root_source = "misc/tests/ra8_esp_hosted_osi_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <string.h>
        \\#include "esp_hosted_os_abstraction.h"
        \\#include "esp_hosted_transport_config.h"
        \\#include "port_esp_hosted_host_os.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_esp_hosted_osi_internal.h"
        \\#include "ra8_esp_hosted_pins.h"
        \\#include "ra8_esp_hosted_port.h"
        \\#include "ra8_log.h"
        \\#include "ra8_port_constants.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_esp_hosted_pins",
        .root_source = "misc/tests/ra8_esp_hosted_pins_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_board_ek_ra8d2_connectors.h"
        \\#include "ra8_esp_hosted_pins.h"
        \\#include "ra8_port_constants.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_esp_hosted_port",
        .root_source = "misc/tests/ra8_esp_hosted_port_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_esp_hosted_pins.h"
        \\#include "ra8_esp_hosted_port.h"
        \\#include "ra8_esp_hosted_port_internal.h"
        \\#include "ra8_port_constants.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_esp_hosted_rtos",
        .root_source = "misc/tests/ra8_esp_hosted_rtos_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "esp_hosted_os_abstraction.h"
        \\#include "port_esp_hosted_host_os.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_esp_hosted_port.h"
        \\#include "ra8_esp_hosted_rtos_internal.h"
        \\#include "ra8_esp_hosted_tx_shim_sync_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_esp_hosted_rtos_pool",
        .root_source = "misc/tests/ra8_esp_hosted_rtos_pool_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "esp_hosted_os_abstraction.h"
        \\#include "port_esp_hosted_host_os.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_esp_hosted_port.h"
        \\#include "ra8_esp_hosted_rtos_internal.h"
        \\#include "ra8_esp_hosted_tx_shim_sync_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_esp_hosted_spi",
        .root_source = "misc/tests/ra8_esp_hosted_spi_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "esp_hosted_os_abstraction.h"
        \\#include "port_esp_hosted_host_os.h"
        \\#include "port_esp_hosted_host_spi.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_board_ek_ra8d2_connectors.h"
        \\#include "ra8_err.h"
        \\#include "ra8_esp_hosted_pins.h"
        \\#include "ra8_esp_hosted_spi_internal.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_io_spi_bus.h"
        \\#include "ra8_io_spi_bus_internal.h"
        \\#include "ra8_pin_interface.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\#include "ra8_spi.h"
        \\#include "transport_drv.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_eth",
        .root_source = "misc/tests/ra8_eth_test.zig",
        .headers =
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_eth.h"
        \\#include "ra8_ether_regs.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_rmac.h"
        \\#include "ra8_rmac_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_eth_coma",
        .root_source = "misc/tests/ra8_eth_coma_test.zig",
        .headers =
        \\#include "ra8_err.h"
        \\#include "ra8_eth_coma.h"
        \\#include "ra8_ether_regs.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_eth_gptp",
        .root_source = "misc/tests/ra8_eth_gptp_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_eth_gptp.h"
        \\#include "ra8_ether_regs.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_mstp_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_eth_gwca",
        .root_source = "misc/tests/ra8_eth_gwca_test.zig",
        .headers =
        \\#include "ra8_err.h"
        \\#include "ra8_eth_gwca.h"
        \\#include "ra8_eth_gwca_internal.h"
        \\#include "ra8_ether_regs.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_eth_gwca_default_cov",
        .root_source = "misc/tests/ra8_eth_gwca_default_cov_test.zig",
        .headers =
        \\#include "ra8_err.h"
        \\#include "ra8_eth_gwca.h"
        \\#include "ra8_eth_gwca_internal.h"
        \\#include "ra8_ether_regs.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_eth_gwca_queue_cov",
        .root_source = "misc/tests/ra8_eth_gwca_queue_cov_test.zig",
        .headers =
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_eth_gwca.h"
        \\#include "ra8_eth_gwca_internal.h"
        \\#include "ra8_ether_regs.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_eth_mfwd",
        .root_source = "misc/tests/ra8_eth_mfwd_test.zig",
        .headers =
        \\#include "ra8_err.h"
        \\#include "ra8_eth_mfwd.h"
        \\#include "ra8_ether_regs.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_etha",
        .root_source = "misc/tests/ra8_etha_test.zig",
        .headers =
        \\#include "ra8_err.h"
        \\#include "ra8_etha.h"
        \\#include "ra8_etha_regs.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_rmac.h"
        \\#include "ra8_rmac_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_etha_mcdc",
        .root_source = "misc/tests/ra8_etha_mcdc_test.zig",
        .headers =
        \\#include <string.h>
        \\#include "eth_frame_fixture.h"
        \\#include "ra8_err.h"
        \\#include "ra8_etha.h"
        \\#include "ra8_etha_regs.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_etha_ring_cfg",
        .root_source = "misc/tests/ra8_etha_ring_cfg_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_etha.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_etha_rmac_edge_cases",
        .root_source = "misc/tests/ra8_etha_rmac_edge_cases_test.zig",
        .headers =
        \\#include "ra8_err.h"
        \\#include "ra8_etha.h"
        \\#include "ra8_etha_regs.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_rmac.h"
        \\#include "ra8_rmac_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_etha_stats_cov",
        .root_source = "misc/tests/ra8_etha_stats_cov_test.zig",
        .headers =
        \\#include "ra8_err.h"
        \\#include "ra8_etha.h"
        \\#include "ra8_etha_regs.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_rmac.h"
        \\#include "ra8_rmac_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_etha_tas",
        .root_source = "misc/tests/ra8_etha_tas_test.zig",
        .headers =
        \\#include "ra8_err.h"
        \\#include "ra8_etha.h"
        \\#include "ra8_etha_regs.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_exception",
        .root_source = "misc/tests/ra8_exception_test.zig",
        .headers =
        \\#include <setjmp.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_exception.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_face_select",
        .root_source = "misc/tests/ra8_face_select_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\extern const uint8_t  k_fixture_ahem[];
        \\extern const uint32_t k_fixture_ahem_len;
        \\#include "ra8_err.h"
        \\#include "reflow.h"
        \\#include "reflow_cache.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fake_time",
        .root_source = "misc/tests/ra8_fake_time_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_time.h"
        \\#include "ra8_time.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fake_world",
        .root_source = "misc/tests/ra8_fake_world_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_world.h"
        \\
        ,
    },
};

pub fn wireMiscSpecs(
    b: *std.Build,
    ctx: special.SpecialContext,
    specs: []const MiscSpec,
    group_prefix: []const u8,
) usize {
    var wanted_any = false;
    for (specs) |spec| {
        if (special.matchesAnySuite(ctx.suite, ctx.filter, spec.name, &.{"misc"})) {
            wanted_any = true;
            break;
        }
    }
    if (!wanted_any) return 0;

    const translate_c_dep = b.dependency("translate_c", .{});
    const wf = b.addWriteFiles();
    const patch_miniz = b.addSystemCommand(&.{ "sh", "-c", "{ echo '#ifndef RA8_PATCHED_MINIZ_H'; echo '#define RA8_PATCHED_MINIZ_H'; sed 's/#pragma once//g' \"$1\"; echo '#endif'; } > \"$2\"", "--" });
    patch_miniz.addFileArg(b.path("../apps/shared_libs/third_party/miniz/miniz.h"));
    const patched_miniz_h = patch_miniz.addOutputFileArg("miniz.h");
    const patched_miniz_dir = patched_miniz_h.dirname();

    var count: usize = 0;
    for (specs, 0..) |spec, idx| {
        if (!special.matchesAnySuite(ctx.suite, ctx.filter, spec.name, &.{"misc"})) continue;

        const mod = b.createModule(.{
            .root_source_file = b.path(spec.root_source),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        for (paths.test_shared_include_dirs) |dir| mod.addIncludePath(b.path(dir));
        for (spec.extra_include_dirs) |dir| mod.addIncludePath(b.path(dir));
        paths.addCommonIncludes(b, mod, ctx.bundle.esp_hosted);

        const full_headers = b.fmt(
            \\#include <stdbool.h>
            \\#include <stddef.h>
            \\#include <stdint.h>
            \\{s}
        , .{spec.headers});
        const hdr_file = wf.add(b.fmt("{s}_{d}_{s}.h", .{ group_prefix, idx, spec.name }), full_headers);
        const t: Translator = .init(translate_c_dep, .{
            .c_source_file = hdr_file,
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .default_init = true,
        });
        t.defineCMacro("RA8_OFF_TARGET", "1");
        t.defineCMacro("UNIT_TEST", "1");
        t.defineCMacro("static_assert", "_Static_assert");
        t.defineCMacro("alignas", "_Alignas");
        t.defineCMacro("alignof", "_Alignof");
        t.defineCMacro("nullptr", "((void*)0)");
        if (spec.is_host) t.defineCMacro("_GNU_SOURCE", "1");
        if (spec.needs_miniz_patch) t.addIncludePath(patched_miniz_dir);
        for (paths.test_shared_include_dirs) |dir| t.addIncludePath(b.path(dir));
        for (spec.extra_include_dirs) |dir| t.addIncludePath(b.path(dir));
        for (paths.common_include_dirs) |dir| t.addIncludePath(b.path(dir));
        for (paths.esp_hosted_include_subdirs) |sub| t.addIncludePath(ctx.bundle.esp_hosted.path(sub));
        mod.addImport("c", t.mod);

        const c_flags: []const []const u8 = if (spec.is_host)
            &.{ "-std=gnu23", "-DRA8_OFF_TARGET", "-DUNIT_TEST", "-D_GNU_SOURCE", "-Wall", "-Wextra", "-Werror" }
        else
            &paths.unit_test_c_flags;
        for (spec.extra_c_sources) |src| {
            mod.addCSourceFile(.{ .file = b.path(src), .flags = c_flags });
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
