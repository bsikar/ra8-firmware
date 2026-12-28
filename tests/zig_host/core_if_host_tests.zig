// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig `core`, `if` (`*_ra8`), and `host` test suites.

const std = @import("std");
const repo = @import("repo.zig");
const workspace = @import("../../build/workspace/all.zig");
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
    extra_defines: []const MacroDef = &.{},
    link_mode: LinkMode = .core_hal,
};

const specs = [_]SuiteSpec{
    .{
        .suite = "core",
        .name = "test_ra8_boot_region",
        .root_source = "core/tests/ra8_boot_region.zig",
        .headers = "",
    },
    .{
        .suite = "core",
        .name = "test_ra8_device_geometry",
        .root_source = "core/tests/ra8_device_geometry.zig",
        .headers = "",
    },
    .{
        .suite = "core",
        .name = "test_ra8_error_sink_log",
        .root_source = "core/tests/ra8_error_sink_log.zig",
        .headers = "",
    },
    .{
        .suite = "core",
        .name = "test_ra8_freestanding",
        .root_source = "core/tests/ra8_freestanding.zig",
        .headers = "",
        .extra_defines = &.{.{ .name = "RA8_TEST_FREESTANDING", .value = "1" }},
        .link_mode = .freestanding_prefixed,
    },
    .{
        .suite = "core",
        .name = "test_ra8_infrastructure",
        .root_source = "core/tests/ra8_infrastructure.zig",
        .headers = "",
    },
    .{
        .suite = "core",
        .name = "test_ra8_io_log_cov",
        .root_source = "core/tests/ra8_io_log_cov.zig",
        .headers = "",
    },
    .{
        .suite = "core",
        .name = "test_ra8_io_stream",
        .root_source = "core/tests/ra8_io_stream.zig",
        .headers = "",
    },
    .{
        .suite = "core",
        .name = "test_ra8_io_stream_blockdev_cov",
        .root_source = "core/tests/ra8_io_stream_blockdev_cov.zig",
        .headers = "",
    },
    .{
        .suite = "core",
        .name = "test_ra8_io_stream_posix",
        .root_source = "core/tests/ra8_io_stream_posix.zig",
        .headers = "",
    },
    .{
        .suite = "core",
        .name = "test_ra8_io_stream_uart_cov",
        .root_source = "core/tests/ra8_io_stream_uart_cov.zig",
        .headers = "",
    },
    .{
        .suite = "core",
        .name = "test_ra8_log",
        .root_source = "core/tests/ra8_log.zig",
        .headers = "",
        .extra_defines = &.{.{ .name = "RA8_LOG_LEVEL", .value = "4" }},
    },
    .{
        .suite = "core",
        .name = "test_ra8_log_host_safety",
        .root_source = "core/tests/ra8_log_host_safety.zig",
        .headers = "",
    },
    .{
        .suite = "core",
        .name = "test_ra8_rand_stub",
        .root_source = "core/tests/ra8_rand_stub.zig",
        .headers = "",
        .extra_defines = &.{.{ .name = "RA8_TEST_FREESTANDING", .value = "1" }},
        .link_mode = .freestanding_prefixed,
    },
    .{
        .suite = "core",
        .name = "test_ra8_slab",
        .root_source = "core/tests/ra8_slab.zig",
        .headers = "",
    },
    .{
        .suite = "core",
        .name = "test_ra8_test_file",
        .root_source = "core/tests/ra8_test_file.zig",
        .headers = "",
    },
    .{
        .suite = "core",
        .name = "test_ra8_test_output",
        .root_source = "core/tests/ra8_test_output.zig",
        .headers = "",
    },
    .{
        .suite = "core",
        .name = "test_ra8_time_interface_systick",
        .root_source = "core/tests/ra8_time_interface_systick.zig",
        .headers = "",
    },
    .{
        .suite = "core",
        .name = "test_ra8_unity_output",
        .root_source = "core/tests/ra8_unity_output.zig",
        .headers = "",
    },
    .{
        .suite = "core",
        .name = "test_ra8_vmem",
        .root_source = "core/tests/ra8_vmem.zig",
        .headers = "",
    },
    .{
        .suite = "core",
        .name = "test_ra8_vreg",
        .root_source = "core/tests/ra8_vreg.zig",
        .headers = "",
    },
    .{
        .suite = "core",
        .name = "test_ra8_vsource",
        .root_source = "core/tests/ra8_vsource.zig",
        .headers = "",
    },
    .{
        .suite = "core",
        .name = "test_ra8p1_ereader_budget",
        .root_source = "core/tests/ra8p1_ereader_budget.zig",
        .headers = "",
    },
    .{
        .suite = "if",
        .name = "test_fw_if_clock_ra8",
        .root_source = "if/tests/fw_if_clock_ra8.zig",
        .headers = "",
    },
    .{
        .suite = "if",
        .name = "test_fw_if_pwm_ra8",
        .root_source = "if/tests/fw_if_pwm_ra8.zig",
        .headers = "",
    },
    .{
        .suite = "if",
        .name = "test_fw_if_timer_ra8",
        .root_source = "if/tests/fw_if_timer_ra8.zig",
        .headers = "",
    },
    .{
        .suite = "host",
        .name = "test_ra8_fs_exfat",
        .root_source = "host/tests/exfat_fs.zig",
        .headers = "",
        .link_mode = .ra8_fs_only,
    },
};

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

    const ra8_regs_mod = ctx.bundle.zig_archives.ra8_regs_mod;
    const fw_if_api_mod = workspace.dependency(b, "if", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_if_api");
    const if_ra8_cgc_mod = workspace.dependency(b, "if_ra8_cgc", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("if_ra8_cgc");
    const if_ra8_gpt_mod = workspace.dependency(b, "if_ra8_gpt", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("if_ra8_gpt");
    var count: usize = 0;

    for (specs) |spec| {
        const suites: []const []const u8 = if (std.mem.eql(u8, spec.suite, "host"))
            &.{ "host", "storage", "storage_special" }
        else
            &.{spec.suite};
        if (!special_tests.matchesAnySuite(ctx, spec.name, suites)) {
            continue;
        }
        const test_mod = b.createModule(.{
            .root_source_file = repo.path(b, spec.root_source),
            .target = ctx.target,
            .optimize = ctx.host_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        if (std.mem.eql(u8, spec.suite, "host")) {
            test_mod.addImport("fw_fs", ctx.bundle.zig_archives.fw_fs_mod);
        } else {
            if (std.mem.eql(u8, spec.name, "test_ra8_io_stream_posix")) {
                test_mod.addImport("ra8_posix", ctx.bundle.zig_archives.ra8_posix_mod);
                test_mod.addImport("ra8_io", ctx.bundle.zig_archives.ra8_io_mod);
            } else {
                test_mod.addImport("ra8_io", ctx.bundle.zig_archives.ra8_io.root_module);
            }
            test_mod.addImport("ra8_regs", ra8_regs_mod);
            test_mod.addImport("fw_mem", ctx.bundle.zig_archives.fw_mem_mod);
            test_mod.addImport("ra8_board_ra8p1", ctx.bundle.zig_archives.board_ra8p1_prefixed.root_module);
            test_mod.addImport("fw_if_api", fw_if_api_mod);
            test_mod.addImport("if_ra8_cgc", if_ra8_cgc_mod);
            test_mod.addImport("if_ra8_gpt", if_ra8_gpt_mod);
            if (spec.link_mode != .core_hal) {
                test_mod.addImport("fw_core", ctx.bundle.zig_archives.fw_core_mod);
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
            .ra8_fs_only => exe.root_module.linkLibrary(ctx.bundle.zig_archives.fw_fs),
        }
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special_tests.recordTest(b, ctx.manifest, spec.suite, spec.name);
        count += 1;
    }
    return count;
}
