// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig `storage` test suites ported from C (`RA8FW-1567`, part 2).

const std = @import("std");
const storage_tests = @import("storage_tests.zig");
const special = @import("special_tests.zig");

const SuiteSpec = storage_tests.SuiteSpec;

const specs = [_]SuiteSpec{
    .{ .name = "test_ra8_fs_fat_fileio_cov", .root_source = "storage/tests/ra8_fs_fat_fileio_cov.zig" },
    .{ .name = "test_ra8_fs_fat_fmt_mcdc", .root_source = "storage/tests/ra8_fs_fat_fmt_mcdc.zig" },
    .{ .name = "test_ra8_fs_fat_guards_mcdc", .root_source = "storage/tests/ra8_fs_fat_guards_mcdc.zig" },
    .{ .name = "test_ra8_fs_fat_lfn_cov", .root_source = "storage/tests/ra8_fs_fat_lfn_cov.zig" },
    .{ .name = "test_ra8_fs_fat_lfn_mcdc", .root_source = "storage/tests/ra8_fs_fat_lfn_mcdc.zig" },
    .{ .name = "test_ra8_fs_fat_mcdc", .root_source = "storage/tests/ra8_fs_fat_mcdc.zig" },
    .{ .name = "test_ra8_fs_fat_mount_cov", .root_source = "storage/tests/ra8_fs_fat_mount_cov.zig" },
    .{ .name = "test_ra8_fs_fat_name_cov", .root_source = "storage/tests/ra8_fs_fat_name_cov.zig" },
    .{ .name = "test_ra8_fs_fat_name_mcdc", .root_source = "storage/tests/ra8_fs_fat_name_mcdc.zig" },
    .{ .name = "test_ra8_fs_fat_truncate", .root_source = "storage/tests/ra8_fs_fat_truncate.zig" },
    .{ .name = "test_ra8_fs_fat_variants", .root_source = "storage/tests/ra8_fs_fat_variants.zig" },
    .{ .name = "test_ra8_fs_format", .root_source = "storage/tests/ra8_fs_format.zig" },
    .{ .name = "test_ra8_fs_format_exfat", .root_source = "storage/tests/ra8_fs_format_exfat.zig" },
    .{ .name = "test_ra8_fs_label", .root_source = "storage/tests/ra8_fs_label.zig" },
    .{ .name = "test_ra8_fs_large_media", .root_source = "storage/tests/ra8_fs_large_media.zig" },
    .{ .name = "test_ra8_fs_lfn", .root_source = "storage/tests/ra8_fs_lfn.zig" },
    .{ .name = "test_ra8_fs_lfn_erase", .root_source = "storage/tests/ra8_fs_lfn_erase.zig" },
    .{ .name = "test_ra8_fs_lfn_write", .root_source = "storage/tests/ra8_fs_lfn_write.zig" },
    .{ .name = "test_ra8_fs_lfn_write_cov", .root_source = "storage/tests/ra8_fs_lfn_write_cov.zig" },
    .{ .name = "test_ra8_fs_lfn_write_mcdc", .root_source = "storage/tests/ra8_fs_lfn_write_mcdc.zig" },
    .{ .name = "test_ra8_fs_lock", .root_source = "storage/tests/ra8_fs_lock.zig" },
    .{ .name = "test_ra8_fs_meta_cov", .root_source = "storage/tests/ra8_fs_meta_cov.zig" },
    .{ .name = "test_ra8_fs_mkdir", .root_source = "storage/tests/ra8_fs_mkdir.zig" },
    .{ .name = "test_ra8_fs_mount_partition", .root_source = "storage/tests/ra8_fs_mount_partition.zig" },
    .{ .name = "test_ra8_fs_mount_reuse", .root_source = "storage/tests/ra8_fs_mount_reuse.zig" },
    .{ .name = "test_ra8_fs_rmdir", .root_source = "storage/tests/ra8_fs_rmdir.zig" },
    .{ .name = "test_ra8_fs_space", .root_source = "storage/tests/ra8_fs_space.zig" },
    .{ .name = "test_ra8_fs_stat", .root_source = "storage/tests/ra8_fs_stat.zig" },
    .{ .name = "test_ra8_fs_timestamps", .root_source = "storage/tests/ra8_fs_timestamps.zig" },
    .{ .name = "test_ra8_fs_timestamps_exfat", .root_source = "storage/tests/ra8_fs_timestamps_exfat.zig" },
};

pub fn wireStorageSuites(b: *std.Build, ctx: special.SpecialContext) usize {
    return storage_tests.wireSpecList(b, ctx, &specs);
}
