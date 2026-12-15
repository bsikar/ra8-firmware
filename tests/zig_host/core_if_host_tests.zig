// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig `core`, `if` (`*_ra8`), and `host` test suites ported from C.

const std = @import("std");
const Translator = @import("translate_c").Translator;
const paths = @import("paths.zig");
const special_tests = @import("special_tests.zig");

const MacroDef = struct {
    name: []const u8,
    value: []const u8,
};

const LinkMode = enum {
    core_hal,
    freestanding_prefixed,
    ra8_fs_only,
};

const SuiteSpec = struct {
    suite: []const u8,
    name: []const u8,
    root_source: []const u8,
    headers: []const u8,
    extra_include_dirs: []const []const u8 = &.{},
    extra_c_sources: []const []const u8 = &.{},
    extra_defines: []const MacroDef = &.{},
    link_mode: LinkMode = .core_hal,
};

const specs = [_]SuiteSpec{
    .{
        .suite = "core",
        .name = "test_ra8_boot_region",
        .root_source = "core/tests/ra8_boot_region_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\
        ,
    },
    .{
        .suite = "core",
        .name = "test_ra8_device_geometry",
        .root_source = "core/tests/ra8_device_geometry_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include "ra8_device.h"
        \\
        ,
    },
    .{
        .suite = "core",
        .name = "test_ra8_error_sink_log",
        .root_source = "core/tests/ra8_error_sink_log_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_log.h"
        \\
        ,
    },
    .{
        .suite = "core",
        .name = "test_ra8_freestanding",
        .root_source = "core/tests/ra8_freestanding_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\
        ,
        .extra_defines = &.{.{ .name = "RA8_TEST_FREESTANDING", .value = "1" }},
        .link_mode = .freestanding_prefixed,
    },
    .{
        .suite = "core",
        .name = "test_ra8_infrastructure",
        .root_source = "core/tests/ra8_infrastructure_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .suite = "core",
        .name = "test_ra8_io_log_cov",
        .root_source = "core/tests/ra8_io_log_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_io_log.h"
        \\#include "ra8_io_stream.h"
        \\#include "ra8_io_stream_ram.h"
        \\#include "ra8_log.h"
        \\
        ,
    },
    .{
        .suite = "core",
        .name = "test_ra8_io_stream",
        .root_source = "core/tests/ra8_io_stream_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_io_blockdev.h"
        \\#include "ra8_io_blockdev_ram.h"
        \\#include "ra8_io_log.h"
        \\#include "ra8_io_stream.h"
        \\#include "ra8_io_stream_backend.h"
        \\#include "ra8_io_stream_blockdev.h"
        \\#include "ra8_io_stream_ram.h"
        \\#include "ra8_io_stream_uart.h"
        \\#include "ra8_io_stream_usbcdc.h"
        \\#include "ra8_log.h"
        \\
        ,
    },
    .{
        .suite = "core",
        .name = "test_ra8_io_stream_blockdev_cov",
        .root_source = "core/tests/ra8_io_stream_blockdev_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_io_blockdev.h"
        \\#include "ra8_io_blockdev_ram.h"
        \\#include "ra8_io_stream.h"
        \\#include "ra8_io_stream_blockdev.h"
        \\
        ,
    },
    .{
        .suite = "core",
        .name = "test_ra8_io_stream_posix",
        .root_source = "core/tests/ra8_io_stream_posix_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <errno.h>
        \\#include <stdint.h>
        \\#include <unistd.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_io_stream.h"
        \\#include "ra8_io_stream_posix.h"
        \\#include "ra8_io_stream_posix_internal.h"
        \\
        ,
        .extra_include_dirs = &.{ "../port/posix/inc", "../port/posix/src" },
    },
    .{
        .suite = "core",
        .name = "test_ra8_io_stream_uart_cov",
        .root_source = "core/tests/ra8_io_stream_uart_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_io_stream.h"
        \\#include "ra8_io_stream_uart.h"
        \\
        ,
    },
    .{
        .suite = "core",
        .name = "test_ra8_log",
        .root_source = "core/tests/ra8_log_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_log.h"
        \\
        ,
        .extra_defines = &.{.{ .name = "RA8_LOG_LEVEL", .value = "4" }},
    },
    .{
        .suite = "core",
        .name = "test_ra8_log_host_safety",
        .root_source = "core/tests/ra8_log_host_safety_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_log.h"
        \\
        ,
    },
    .{
        .suite = "core",
        .name = "test_ra8_rand_stub",
        .root_source = "core/tests/ra8_rand_stub_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\
        ,
        .extra_defines = &.{.{ .name = "RA8_TEST_FREESTANDING", .value = "1" }},
        .link_mode = .freestanding_prefixed,
    },
    .{
        .suite = "core",
        .name = "test_ra8_slab",
        .root_source = "core/tests/ra8_slab_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_log.h"
        \\
        ,
    },
    .{
        .suite = "core",
        .name = "test_ra8_test_file",
        .root_source = "core/tests/ra8_test_file_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <errno.h>
        \\#include <fcntl.h>
        \\#include <stdint.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include <sys/stat.h>
        \\#include <sys/types.h>
        \\#include <unistd.h>
        \\#include "ra8_test_file.h"
        \\#include "ra8_test_file_posix.h"
        \\#include "ra8_test_output.h"
        \\
        ,
    },
    .{
        .suite = "core",
        .name = "test_ra8_test_output",
        .root_source = "core/tests/ra8_test_output_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <errno.h>
        \\#include <signal.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include <unistd.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_test_output.h"
        \\
        ,
    },
    .{
        .suite = "core",
        .name = "test_ra8_time_interface_systick",
        .root_source = "core/tests/ra8_time_interface_systick_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include "ra8_time.h"
        \\
        ,
    },
    .{
        .suite = "core",
        .name = "test_ra8_unity_output",
        .root_source = "core/tests/ra8_unity_output_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <errno.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include <sys/wait.h>
        \\#include <unistd.h>
        \\#include "ra8_attributes.h"
        \\#include "unity_minimal.h"
        \\
        ,
    },
    .{
        .suite = "core",
        .name = "test_ra8_vmem",
        .root_source = "core/tests/ra8_vmem_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_log.h"
        \\#include "ra8_vmem.h"
        \\
        ,
    },
    .{
        .suite = "core",
        .name = "test_ra8_vreg",
        .root_source = "core/tests/ra8_vreg_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_vreg_regs.h"
        \\
        ,
    },
    .{
        .suite = "core",
        .name = "test_ra8_vsource",
        .root_source = "core/tests/ra8_vsource_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_log.h"
        \\#include "ra8_vmem.h"
        \\#include "ra8_vsource.h"
        \\
        ,
    },
    .{
        .suite = "core",
        .name = "test_ra8p1_ereader_budget",
        .root_source = "core/tests/ra8p1_ereader_budget_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include "ra8_board_memmap.h"
        \\#include "ra8_board_ra8p1.h"
        \\#include "ra8_device.h"
        \\#include "ra8_err.h"
        \\
        ,
        .extra_include_dirs = &.{"../libs/ra8_board_ra8p1/inc"},
    },
    .{
        .suite = "if",
        .name = "test_fw_if_clock_ra8",
        .root_source = "if/tests/fw_if_clock_ra8_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fw_if_clock.h"
        \\#include "fw_if_clock_ra8.h"
        \\#include "ra8_cgc.h"
        \\#include "ra8_err.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .suite = "if",
        .name = "test_fw_if_pwm_ra8",
        .root_source = "if/tests/fw_if_pwm_ra8_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fw_if_pwm.h"
        \\#include "fw_if_pwm_ra8.h"
        \\#include "fw_if_timer.h"
        \\#include "fw_if_timer_ra8.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_gpt.h"
        \\
        ,
    },
    .{
        .suite = "if",
        .name = "test_fw_if_timer_ra8",
        .root_source = "if/tests/fw_if_timer_ra8_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fw_if_timer.h"
        \\#include "fw_if_timer_ra8.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_gpt.h"
        \\
        ,
    },
    .{
        .suite = "host",
        .name = "test_ra8_fs_exfat",
        .root_source = "host/tests/exfat_fs_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include <unistd.h>
        \\#include "ra8_fs.h"
        \\#include "ra8_test_file.h"
        \\#include "ra8_test_file_posix.h"
        \\#include "ra8_test_output.h"
        \\
        ,
        .link_mode = .ra8_fs_only,
    },
};

fn translateHeaders(
    b: *std.Build,
    ctx: special_tests.SpecialContext,
    translate_c_dep: *std.Build.Dependency,
    spec: SuiteSpec,
    idx: usize,
) *std.Build.Module {
    const wf = b.addWriteFiles();
    const hdr_file = wf.add(b.fmt("core_if_host_{d}_c_api.h", .{idx}), spec.headers);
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
    for (spec.extra_defines) |def| {
        translator.defineCMacro(def.name, def.value);
    }
    for (spec.extra_include_dirs) |dir| {
        translator.addIncludePath(b.path(dir));
    }
    for (paths.test_shared_include_dirs) |dir| {
        translator.addIncludePath(b.path(dir));
    }
    paths.addTranslatorCommonIncludes(b, &translator);
    return translator.mod;
}

pub fn wireCoreIfHostSuites(b: *std.Build, ctx: special_tests.SpecialContext) usize {
    var wanted_any = false;
    for (specs) |spec| {
        const suites: []const []const u8 = if (std.mem.eql(u8, spec.suite, "host"))
            &.{ "host", "storage", "storage_special" }
        else
            &.{spec.suite};
        if (special_tests.matchesAnySuite(ctx, spec.name, suites)) {
            wanted_any = true;
            break;
        }
    }
    if (!wanted_any) return 0;

    const translate_c_dep = b.dependency("translate_c", .{});
    const soc_ra8_mod = b.dependency("soc_ra8", .{}).module("soc_ra8");
    var count: usize = 0;

    for (specs, 0..) |spec, idx| {
        const suites: []const []const u8 = if (std.mem.eql(u8, spec.suite, "host"))
            &.{ "host", "storage", "storage_special" }
        else
            &.{spec.suite};
        if (!special_tests.matchesAnySuite(ctx, spec.name, suites)) {
            continue;
        }
        const c_mod = translateHeaders(b, ctx, translate_c_dep, spec, idx);
        const test_mod = b.createModule(.{
            .root_source_file = b.path(spec.root_source),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        test_mod.addImport("c", c_mod);
        test_mod.addImport("ra8_io", ctx.bundle.zig_archives.ra8_io.root_module);
        test_mod.addImport("soc_ra8", soc_ra8_mod);
        test_mod.addImport("ra8_mem", b.dependency("ra8_mem", .{}).module("ra8_mem"));
        test_mod.addImport("ra8_board_ra8p1", ctx.bundle.zig_archives.board_ra8p1_prefixed.root_module);
        const hal_ext_mod = b.createModule(.{
            .root_source_file = b.path("support/zig/ra8_hal_ext.zig"),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
        });
        test_mod.addImport("ra8_hal_ext", hal_ext_mod);

        if (spec.extra_c_sources.len > 0) {
            for (spec.extra_include_dirs) |dir| {
                test_mod.addIncludePath(b.path(dir));
            }
            paths.addCommonIncludes(b, test_mod, ctx.bundle.c6proto);
            for (spec.extra_c_sources) |src| {
                test_mod.addCSourceFile(.{
                    .file = b.path(src),
                    .flags = &paths.special_test_c_flags,
                });
            }
        }

        const exe = b.addTest(.{
            .name = spec.name,
            .root_module = test_mod,
            .use_llvm = true,
            .use_lld = true,
        });
        if (std.mem.eql(u8, spec.name, "test_ra8_io_stream_posix")) {
            exe.root_module.linkLibrary(ctx.bundle.zig_archives.ra8_posix);
        }
        switch (spec.link_mode) {
            .core_hal => ctx.bundle.attach(exe, ctx.target),
            .freestanding_prefixed => {
                exe.root_module.linkLibrary(ctx.bundle.zig_archives.core_freestanding_prefixed);
                exe.root_module.addImport("ra8_freestanding", ctx.bundle.zig_archives.ra8_freestanding_prefixed_mod);
            },
            .ra8_fs_only => exe.root_module.linkLibrary(ctx.bundle.zig_archives.ra8_fs),
        }
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special_tests.recordTest(b, ctx.manifest, spec.suite, spec.name);
        count += 1;
    }
    return count;
}
