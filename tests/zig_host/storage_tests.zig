// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig `storage` test suites ported from C (`RA8FW-1567`, part 1).

const std = @import("std");
const workspace = @import("../../build/workspace/all.zig");
const repo = @import("repo.zig");
const special = @import("special_tests.zig");

pub const SuiteSpec = struct {
    name: []const u8,
    root_source: []const u8,
};

const specs = [_]SuiteSpec{
    .{ .name = "test_ra8_fs", .root_source = "storage/tests/ra8_fs.zig" },
    .{ .name = "test_ra8_fs_4kn", .root_source = "storage/tests/ra8_fs_4kn.zig" },
    .{ .name = "test_ra8_fs_alloc_cov", .root_source = "storage/tests/ra8_fs_alloc_cov.zig" },
    .{ .name = "test_ra8_fs_alloc_perf", .root_source = "storage/tests/ra8_fs_alloc_perf.zig" },
    .{ .name = "test_ra8_fs_alloc_state", .root_source = "storage/tests/ra8_fs_alloc_state.zig" },
    .{ .name = "test_ra8_fs_attr", .root_source = "storage/tests/ra8_fs_attr.zig" },
    .{ .name = "test_ra8_fs_check", .root_source = "storage/tests/ra8_fs_check.zig" },
    .{ .name = "test_ra8_fs_check_bounds", .root_source = "storage/tests/ra8_fs_check_bounds.zig" },
    .{ .name = "test_ra8_fs_check_mcdc", .root_source = "storage/tests/ra8_fs_check_mcdc.zig" },
    .{ .name = "test_ra8_fs_exfat_blockdev_cov", .root_source = "storage/tests/ra8_fs_exfat_blockdev_cov.zig" },
    .{ .name = "test_ra8_fs_exfat_dir_growth", .root_source = "storage/tests/ra8_fs_exfat_dir_growth.zig" },
    .{ .name = "test_ra8_fs_exfat_dirs", .root_source = "storage/tests/ra8_fs_exfat_dirs.zig" },
    .{ .name = "test_ra8_fs_exfat_dirs_cov", .root_source = "storage/tests/ra8_fs_exfat_dirs_cov.zig" },
    .{ .name = "test_ra8_fs_exfat_large_file", .root_source = "storage/tests/ra8_fs_exfat_large_file.zig" },
    .{ .name = "test_ra8_fs_exfat_rename_long", .root_source = "storage/tests/ra8_fs_exfat_rename_long.zig" },
    .{ .name = "test_ra8_fs_exfat_stream", .root_source = "storage/tests/ra8_fs_exfat_stream.zig" },
    .{ .name = "test_ra8_fs_exfat_stream_chain", .root_source = "storage/tests/ra8_fs_exfat_stream_chain.zig" },
    .{ .name = "test_ra8_fs_exfat_stream_cov", .root_source = "storage/tests/ra8_fs_exfat_stream_cov.zig" },
    .{ .name = "test_ra8_fs_exfat_stream_vdl", .root_source = "storage/tests/ra8_fs_exfat_stream_vdl.zig" },
    .{ .name = "test_ra8_fs_exfat_truncate", .root_source = "storage/tests/ra8_fs_exfat_truncate.zig" },
    .{ .name = "test_ra8_fs_exfat_write_file", .root_source = "storage/tests/ra8_fs_exfat_write_file.zig" },
    .{ .name = "test_ra8_fs_fat", .root_source = "storage/tests/ra8_fs_fat.zig" },
    .{ .name = "test_ra8_fs_fat_dir_list_cov", .root_source = "storage/tests/ra8_fs_fat_dir_list_cov.zig" },
    .{ .name = "test_ra8_fs_fat_dir_mutate_cov", .root_source = "storage/tests/ra8_fs_fat_dir_mutate_cov.zig" },
    .{ .name = "test_ra8_fs_fat_exfat_mutate_cov", .root_source = "storage/tests/ra8_fs_fat_exfat_mutate_cov.zig" },
    .{ .name = "test_ra8_fs_fat_exfat_read_cov", .root_source = "storage/tests/ra8_fs_fat_exfat_read_cov.zig" },
    .{ .name = "test_ra8_fs_fat_exfat_write_bmp_cov", .root_source = "storage/tests/ra8_fs_fat_exfat_write_bmp_cov.zig" },
    .{ .name = "test_ra8_fs_fat_exfat_write_dir_cov", .root_source = "storage/tests/ra8_fs_fat_exfat_write_dir_cov.zig" },
    .{ .name = "test_ra8_fs_fat_file_err_cov", .root_source = "storage/tests/ra8_fs_fat_file_err_cov.zig" },
    .{ .name = "test_ra8_fs_fat_file_open_cov", .root_source = "storage/tests/ra8_fs_fat_file_open_cov.zig" },
};

fn createCompatModule(b: *std.Build, ctx: special.SpecialContext) *std.Build.Module {
    const ra8_regs_mod = ctx.bundle.zig_archives.ra8_regs_mod;
    const host_common_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/host_common_api.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
    });
    host_common_mod.addImport("fw_core", ctx.bundle.zig_archives.fw_core_mod);
    host_common_mod.addImport("ra8_regs", ra8_regs_mod);

    const compat_mod = b.createModule(.{
        .root_source_file = repo.path(b, "support/zig/storage_api.zig"),
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = true,
    });
    compat_mod.addImport("host_common_api", host_common_mod);
    compat_mod.addImport("ra8_sdmmc_spi", ctx.bundle.zig_archives.sdmmc_mod);
    compat_mod.addImport("fw_ftl", workspace.dependency(b, "fw_ftl", .{ .target = ctx.target, .optimize = ctx.zig_optimize }).module("fw_ftl"));
    compat_mod.addImport("ra8_regs", ra8_regs_mod);
    return compat_mod;
}

pub fn wireSpecList(
    b: *std.Build,
    ctx: special.SpecialContext,
    list: []const SuiteSpec,
) usize {
    var wanted_any = false;
    for (list) |spec| {
        if (special.matchesAnySuite(ctx, spec.name, &.{"storage"})) {
            wanted_any = true;
            break;
        }
    }
    if (!wanted_any) return 0;

    const compat_mod = createCompatModule(b, ctx);
    var count: usize = 0;

    for (list) |spec| {
        if (!special.matchesAnySuite(ctx, spec.name, &.{"storage"})) continue;

        const test_mod = b.createModule(.{
            .root_source_file = repo.path(b, spec.root_source),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        test_mod.addImport("storage_api", compat_mod);
        test_mod.addImport("fw_fs", ctx.bundle.zig_archives.fw_fs.root_module);
        test_mod.addImport("ra8_io", ctx.bundle.zig_archives.ra8_io.root_module);

        const exe = b.addTest(.{
            .name = spec.name,
            .root_module = test_mod,
            .use_llvm = true,
            .use_lld = true,
        });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, "storage", spec.name);
        count += 1;
    }
    return count;
}

pub fn wireStorageSuites(b: *std.Build, ctx: special.SpecialContext) usize {
    return wireSpecList(b, ctx, &specs);
}
