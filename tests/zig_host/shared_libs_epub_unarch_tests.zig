// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig-native host unit tests ported from `apps/shared_libs/{epub,unarch}/tests/src/`.
//! Matches the `-Dsuite=apps`, `-Dsuite=app_{epub,unarch}`, `-Dsuite=fuzz`,
//! `-Dsuite=xml_cpp`, and `-Dfilter=...` contract.

const std = @import("std");
const fs_glob = @import("fs_glob.zig");
const paths = @import("paths.zig");
const special = @import("special_tests.zig");

const SuiteSpec = struct {
    name: []const u8,
    suite_name: []const u8,
    root_source_file: []const u8,
    is_fuzz: bool = false,
    also_xml_cpp: bool = false,
};

const common_suites = [_]SuiteSpec{
    // ---- unarch ----
    .{ .name = "fuzz_unarch_gzip", .suite_name = "app_unarch", .root_source_file = "../apps/shared_libs/fw_unarch/tests/fuzz_unarch_gzip_test.zig", .is_fuzz = true },
    .{ .name = "fuzz_unarch_tar", .suite_name = "app_unarch", .root_source_file = "../apps/shared_libs/fw_unarch/tests/fuzz_unarch_tar_test.zig", .is_fuzz = true },
    .{ .name = "fuzz_unarch_xz", .suite_name = "app_unarch", .root_source_file = "../apps/shared_libs/fw_unarch/tests/fuzz_unarch_xz_test.zig", .is_fuzz = true },
    .{ .name = "test_unarch_gzip", .suite_name = "app_unarch", .root_source_file = "../apps/shared_libs/fw_unarch/tests/unarch_gzip_test.zig" },
    .{ .name = "test_unarch_tar", .suite_name = "app_unarch", .root_source_file = "../apps/shared_libs/fw_unarch/tests/unarch_tar_test.zig" },
    .{ .name = "test_unarch_xz", .suite_name = "app_unarch", .root_source_file = "../apps/shared_libs/fw_unarch/tests/unarch_xz_test.zig" },
    // ---- epub ----
    .{ .name = "fuzz_epub", .suite_name = "app_epub", .root_source_file = "../apps/shared_libs/fw_epub/tests/fuzz_epub_test.zig", .is_fuzz = true },
    .{ .name = "test_epub", .suite_name = "app_epub", .root_source_file = "../apps/shared_libs/fw_epub/tests/epub_c_test.zig" },
    .{ .name = "test_epub_chapter", .suite_name = "app_epub", .root_source_file = "../apps/shared_libs/fw_epub/tests/epub_chapter_c_test.zig" },
    .{ .name = "test_epub_chapter_cov", .suite_name = "app_epub", .root_source_file = "../apps/shared_libs/fw_epub/tests/epub_chapter_cov_c_test.zig" },
    .{ .name = "test_epub_entry", .suite_name = "app_epub", .root_source_file = "../apps/shared_libs/fw_epub/tests/epub_entry_c_test.zig" },
    .{ .name = "test_epub_fs", .suite_name = "app_epub", .root_source_file = "../apps/shared_libs/fw_epub/tests/epub_fs_c_test.zig" },
    .{ .name = "test_epub_guards", .suite_name = "app_epub", .root_source_file = "../apps/shared_libs/fw_epub/tests/epub_guards_c_test.zig" },
    .{ .name = "test_epub_img_tiles", .suite_name = "app_epub", .root_source_file = "../apps/shared_libs/fw_epub/tests/epub_img_tiles_c_test.zig" },
    .{ .name = "test_epub_miniz_alloc", .suite_name = "app_epub", .root_source_file = "../apps/shared_libs/fw_epub/tests/epub_miniz_alloc_c_test.zig" },
    .{ .name = "test_epub_open", .suite_name = "app_epub", .root_source_file = "../apps/shared_libs/fw_epub/tests/epub_open_c_test.zig" },
    .{ .name = "test_epub_open_cov", .suite_name = "app_epub", .root_source_file = "../apps/shared_libs/fw_epub/tests/epub_open_cov_c_test.zig" },
    .{ .name = "test_epub_open_extract_cov", .suite_name = "app_epub", .root_source_file = "../apps/shared_libs/fw_epub/tests/epub_open_extract_cov_c_test.zig" },
    .{ .name = "test_epub_streaming", .suite_name = "app_epub", .root_source_file = "../apps/shared_libs/fw_epub/tests/epub_streaming_c_test.zig" },
    .{ .name = "test_epub_tile_prefetch", .suite_name = "app_epub", .root_source_file = "../apps/shared_libs/fw_epub/tests/epub_tile_prefetch_c_test.zig" },
    .{ .name = "test_epub_xml_shim", .suite_name = "app_epub", .root_source_file = "../apps/shared_libs/fw_epub/tests/epub_xml_shim_c_test.zig", .also_xml_cpp = true },
    .{ .name = "test_epub_xml_shim_cov2", .suite_name = "app_epub", .root_source_file = "../apps/shared_libs/fw_epub/tests/epub_xml_shim_cov2_c_test.zig", .also_xml_cpp = true },
};

pub fn wireEpubAndUnarchTests(b: *std.Build, ctx: special.SpecialContext) usize {
    var count: usize = 0;
    const repo_root = fs_glob.absolutePath(b, "..");
    const opts = b.addOptions();
    opts.addOption([]const u8, "repo_root", repo_root);

    const compat_mod = b.createModule(.{
        .root_source_file = b.path("../apps/shared_libs/fw_epub/tests/epub_test_compat.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });
    compat_mod.addOptions("build_options", opts);
    compat_mod.addImport("fw_core", ctx.bundle.zig_archives.fw_core_mod);
    compat_mod.addImport("fw_epub", ctx.bundle.zig_archives.epub_mod);
    compat_mod.addImport("fw_jof", ctx.bundle.zig_archives.jof_mod);
    compat_mod.addImport("fw_mem", ctx.bundle.zig_archives.mem_mod);
    compat_mod.addImport("fw_fs", ctx.bundle.zig_archives.fs_mod);

    for (common_suites) |spec| {
        const matched = if (spec.is_fuzz)
            special.matchesAnySuite(ctx, spec.name, &.{ "apps", spec.suite_name, "fuzz" })
        else if (spec.also_xml_cpp)
            special.matchesAnySuite(ctx, spec.name, &.{ "apps", spec.suite_name, "xml_cpp" })
        else
            special.matchesAnySuite(ctx, spec.name, &.{ "apps", spec.suite_name });
        if (!matched) continue;

        const mod = b.createModule(.{
            .root_source_file = b.path(spec.root_source_file),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        mod.addImport("epub_test_compat", compat_mod);
        mod.addImport("fw_core", ctx.bundle.zig_archives.fw_core_mod);
        mod.addImport("fw_unarch", ctx.bundle.zig_archives.unarch_mod);
        mod.addImport("fw_imgdec", ctx.bundle.zig_archives.imgdec_mod);
        mod.addImport("fw_epub", ctx.bundle.zig_archives.epub_mod);
        paths.addCommonIncludes(b, mod, ctx.bundle.c6proto);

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

    if (ctx.collect_names != null) return count;

    const probe_mod = b.createModule(.{
        .root_source_file = b.path("../apps/shared_libs/fw_epub/tests/epub_probe.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = true,
        .sanitize_c = .off,
    });
    probe_mod.addImport("epub_test_compat", compat_mod);
    paths.addCommonIncludes(b, probe_mod, ctx.bundle.c6proto);
    const probe_exe = b.addExecutable(.{ .name = "epub_probe", .root_module = probe_mod });
    probe_exe.use_llvm = true;
    probe_exe.use_lld = true;
    ctx.bundle.attach(probe_exe, ctx.target);
    const install_probe = b.addInstallArtifact(probe_exe, .{});
    b.step("epub-probe", "Build the host EPUB probe diagnostic tool").dependOn(&install_probe.step);

    return count;
}
