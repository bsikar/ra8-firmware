// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig-native host unit tests ported from `apps/shared_libs/{jof,rabook_compile,rabook_import}/tests/src/`.
//! Matches the `-Dsuite=apps`, `-Dsuite=app_{jof,rabook_compile,rabook_import}`, `-Dsuite=fuzz`, and `-Dfilter=...` contract.

const std = @import("std");
const fs_glob = @import("fs_glob.zig");
const paths = @import("paths.zig");
const special = @import("special_tests.zig");

const SuiteSpec = struct {
    name: []const u8,
    suite_name: []const u8,
    root_source_file: []const u8,
    extra_include_dirs: []const []const u8 = &.{},
    needs_rabook_fixture: bool = false,
    is_fuzz: bool = false,
};

const common_suites = [_]SuiteSpec{
    // ---- jof ----
    .{ .name = "fuzz_jof", .suite_name = "app_jof", .root_source_file = "../apps/shared_libs/fw_jof/tests/fuzz_jof_test.zig", .is_fuzz = true },
    .{ .name = "fuzz_jof_produce", .suite_name = "app_jof", .root_source_file = "../apps/shared_libs/fw_jof/tests/fuzz_jof_produce_test.zig", .is_fuzz = true },
    .{ .name = "test_jof", .suite_name = "app_jof", .root_source_file = "../apps/shared_libs/fw_jof/tests/jof_test.zig" },
    .{ .name = "test_jof_audit", .suite_name = "app_jof", .root_source_file = "../apps/shared_libs/fw_jof/tests/jof_audit_test.zig" },
    .{ .name = "test_jof_edges", .suite_name = "app_jof", .root_source_file = "../apps/shared_libs/fw_jof/tests/jof_edges_test.zig" },
    .{ .name = "test_jof_png_hostile", .suite_name = "app_jof", .root_source_file = "../apps/shared_libs/fw_jof/tests/jof_png_hostile_test.zig" },
    .{ .name = "test_jof_probe_dims", .suite_name = "app_jof", .root_source_file = "../apps/shared_libs/fw_jof/tests/jof_probe_dims_test.zig" },
    .{ .name = "test_jof_produce", .suite_name = "app_jof", .root_source_file = "../apps/shared_libs/fw_jof/tests/jof_produce_test.zig" },
    .{ .name = "test_jof_produce_guards", .suite_name = "app_jof", .root_source_file = "../apps/shared_libs/fw_jof/tests/jof_produce_guards_test.zig" },
    .{ .name = "test_jof_produce_reject", .suite_name = "app_jof", .root_source_file = "../apps/shared_libs/fw_jof/tests/jof_produce_reject_test.zig" },
    .{ .name = "test_jof_produce_webp", .suite_name = "app_jof", .root_source_file = "../apps/shared_libs/fw_jof/tests/jof_produce_webp_test.zig" },
    // ---- rabook_compile ----
    .{
        .name = "test_ra8_rabook_color_parity",
        .suite_name = "app_rabook_compile",
        .root_source_file = "../apps/shared_libs/fw_rabook_compile/tests/fw_rabook_color_parity_test.zig",
    },
    .{
        .name = "test_ra8_rabook_downscale_parity",
        .suite_name = "app_rabook_compile",
        .root_source_file = "../apps/shared_libs/fw_rabook_compile/tests/fw_rabook_downscale_parity_test.zig",
    },
    .{
        .name = "test_rabook_compile",
        .suite_name = "app_rabook_compile",
        .root_source_file = "../apps/shared_libs/fw_rabook_compile/tests/rabook_compile_test.zig",
        .needs_rabook_fixture = true,
    },
    .{
        .name = "test_rabook_compile_cov",
        .suite_name = "app_rabook_compile",
        .root_source_file = "../apps/shared_libs/fw_rabook_compile/tests/rabook_compile_cov_test.zig",
    },
    .{
        .name = "test_rabook_compile_stream",
        .suite_name = "app_rabook_compile",
        .root_source_file = "../apps/shared_libs/fw_rabook_compile/tests/rabook_compile_stream_test.zig",
        .needs_rabook_fixture = true,
    },
    .{
        .name = "test_rabook_container",
        .suite_name = "app_rabook_compile",
        .root_source_file = "../apps/shared_libs/fw_rabook_compile/tests/rabook_container_test.zig",
    },
    .{
        .name = "test_rabook_gray4",
        .suite_name = "app_rabook_compile",
        .root_source_file = "../apps/shared_libs/fw_rabook_compile/tests/rabook_gray4_test.zig",
    },
    .{
        .name = "test_rabook_pipeline",
        .suite_name = "app_rabook_compile",
        .root_source_file = "../apps/shared_libs/fw_rabook_compile/tests/rabook_pipeline_test.zig",
    },
    .{
        .name = "test_rabook_pipeline_err",
        .suite_name = "app_rabook_compile",
        .root_source_file = "../apps/shared_libs/fw_rabook_compile/tests/rabook_pipeline_err_test.zig",
    },
    .{
        .name = "test_rabook_raster",
        .suite_name = "app_rabook_compile",
        .root_source_file = "../apps/shared_libs/fw_rabook_compile/tests/rabook_raster_test.zig",
    },
    .{
        .name = "test_rabook_import_crc",
        .suite_name = "app_rabook_import",
        .root_source_file = "../apps/shared_libs/fw_rabook_import/tests/rabook_import_crc_test.zig",
    },
    .{
        .name = "test_rabook_import",
        .suite_name = "app_rabook_import",
        .root_source_file = "../apps/shared_libs/fw_rabook_import/tests/rabook_import_test.zig",
    },
    .{
        .name = "test_rabook_import_streamed",
        .suite_name = "app_rabook_import",
        .root_source_file = "../apps/shared_libs/fw_rabook_import/tests/rabook_import_streamed_test.zig",
    },
    .{
        .name = "test_rabook_import_m33",
        .suite_name = "app_rabook_import",
        .root_source_file = "../apps/shared_libs/fw_rabook_import/tests/rabook_import_m33_test.zig",
    },
};

pub fn wireJofAndRabookTests(b: *std.Build, ctx: special.SpecialContext) usize {
    var count: usize = 0;

    const fix_mod = b.createModule(.{
        .root_source_file = b.path("../apps/shared_libs/fw_rabook_compile/tests/rabook_compile_test_fixture.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });
    fix_mod.addImport("fw_rabook_compile", ctx.bundle.zig_archives.rabook_compile_mod);

    for (common_suites) |spec| {
        const matched = if (spec.is_fuzz)
            special.matchesAnySuite(ctx, spec.name, &.{ "apps", spec.suite_name, "fuzz" })
        else
            special.matchesAnySuite(ctx, spec.name, &.{ "apps", spec.suite_name });
        if (!matched) continue;

        const za = ctx.bundle.zig_archives;
        const mod = b.createModule(.{
            .root_source_file = b.path(spec.root_source_file),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("fw_core", za.fw_core_mod);
        mod.addImport("fw_fs", za.fw_fs_mod);
        mod.addImport("fw_mem", za.fw_mem_mod);
        mod.addImport("fw_imgdec", za.fw_imgdec_mod);
        mod.addImport("fw_jpeg", za.fw_jpeg_mod);
        mod.addImport("fw_book", za.book_mod);
        mod.addImport("fw_jof", za.jof_mod);
        mod.addImport("fw_compress", za.compress_mod);
        mod.addImport("fw_rabook_compile", za.rabook_compile_mod);
        mod.addImport("fw_rabook_import", za.rabook_import_mod);
        mod.addImport("rabook_parity_fixtures", za.rabook_parity_fixtures_mod);
        for (spec.extra_include_dirs) |inc| mod.addIncludePath(b.path(inc));
        paths.addCommonIncludes(b, mod, ctx.bundle.c6proto);
        if (spec.needs_rabook_fixture) mod.addImport("rabook_compile_test_fixture", fix_mod);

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
