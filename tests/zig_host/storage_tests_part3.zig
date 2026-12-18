// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig `storage` test suites ported from C (`RA8FW-1567`, part 3).

const std = @import("std");
const storage_tests = @import("storage_tests.zig");
const special = @import("special_tests.zig");

const SuiteSpec = storage_tests.SuiteSpec;

const specs = [_]SuiteSpec{
    .{ .name = "test_ra8_fs_truncate_err", .root_source = "storage/tests/ra8_fs_truncate_err_test.zig" },
    .{ .name = "test_ra8_fs_unicode_exfat", .root_source = "storage/tests/ra8_fs_unicode_exfat_test.zig" },
    .{ .name = "test_ra8_fs_unicode_exfat_cov", .root_source = "storage/tests/ra8_fs_unicode_exfat_cov_test.zig" },
    .{ .name = "test_ra8_fs_unicode_exfat_dirs", .root_source = "storage/tests/ra8_fs_unicode_exfat_dirs_test.zig" },
    .{ .name = "test_ra8_fs_unicode_names", .root_source = "storage/tests/ra8_fs_unicode_names_test.zig" },
    .{ .name = "test_ra8_fs_utf", .root_source = "storage/tests/ra8_fs_utf_test.zig" },
    .{ .name = "test_ra8_fs_utime", .root_source = "storage/tests/ra8_fs_utime_test.zig" },
    .{ .name = "test_ra8_ftl_mount", .root_source = "storage/tests/ra8_ftl_mount_test.zig" },
    .{ .name = "test_ra8_io_blockdev", .root_source = "storage/tests/ra8_io_blockdev_test.zig" },
    .{ .name = "test_ra8_io_blockdev_backends", .root_source = "storage/tests/ra8_io_blockdev_backends_test.zig" },
    .{ .name = "test_ra8_io_blockdev_cache", .root_source = "storage/tests/ra8_io_blockdev_cache_test.zig" },
    .{ .name = "test_ra8_io_blockdev_sdhi_cov", .root_source = "storage/tests/ra8_io_blockdev_sdhi_cov_test.zig" },
    .{ .name = "test_ra8_io_blockdev_sdspi_cov", .root_source = "storage/tests/ra8_io_blockdev_sdspi_cov_test.zig" },
    .{ .name = "test_ra8_io_blockdev_usbmsc", .root_source = "storage/tests/ra8_io_blockdev_usbmsc_test.zig" },
    .{ .name = "test_ra8_io_blockdev_vsource", .root_source = "storage/tests/ra8_io_blockdev_vsource_test.zig" },
    .{ .name = "test_ra8_io_blockdev_xspi_cov", .root_source = "storage/tests/ra8_io_blockdev_xspi_cov_test.zig" },
    .{ .name = "test_ra8_io_fsfmt", .root_source = "storage/tests/ra8_io_fsfmt_test.zig" },
    .{ .name = "test_ra8_io_fsfmt_cov", .root_source = "storage/tests/ra8_io_fsfmt_cov_test.zig" },
    .{ .name = "test_ra8_io_vfs", .root_source = "storage/tests/ra8_io_vfs_test.zig" },
    .{ .name = "test_ra8_io_vfs_init_slot", .root_source = "storage/tests/ra8_io_vfs_init_slot_test.zig" },
    .{ .name = "test_ra8_sdcard", .root_source = "storage/tests/ra8_sdcard_test.zig" },
    .{ .name = "test_ra8_sdcard_cov", .root_source = "storage/tests/ra8_sdcard_cov_test.zig" },
    .{ .name = "test_ra8_sdmmc_spi", .root_source = "storage/tests/ra8_sdmmc_spi_test.zig" },
    .{ .name = "test_ra8_sdmmc_spi_read", .root_source = "storage/tests/ra8_sdmmc_spi_read_test.zig" },
    .{ .name = "test_ra8_sdmmc_spi_write", .root_source = "storage/tests/ra8_sdmmc_spi_write_test.zig" },
    .{ .name = "test_ra8_sdramc", .root_source = "storage/tests/ra8_sdramc_test.zig" },
    .{ .name = "test_ra8_sdramc_selfrefresh", .root_source = "storage/tests/ra8_sdramc_selfrefresh_test.zig" },
    .{ .name = "test_ra8_sram", .root_source = "storage/tests/ra8_sram_test.zig" },
    .{ .name = "test_ra8_sram_ecc", .root_source = "storage/tests/ra8_sram_ecc_test.zig" },
};

pub fn wireStorageSuites(b: *std.Build, ctx: special.SpecialContext) usize {
    return storage_tests.wireSpecList(b, ctx, &specs);
}
