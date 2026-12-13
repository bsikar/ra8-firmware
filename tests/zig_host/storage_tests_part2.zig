// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig `storage` test suites ported from C (`RA8FW-1567`, part 2).

const std = @import("std");
const storage_tests = @import("storage_tests.zig");
const special = @import("special_tests.zig");

const SuiteSpec = storage_tests.SuiteSpec;

const specs = [_]SuiteSpec{
    .{
        .name = "test_ra8_fs_fat_fileio_cov",
        .root_source = "storage/tests/ra8_fs_fat_fileio_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_fat_fmt_mcdc",
        .root_source = "storage/tests/ra8_fs_fat_fmt_mcdc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_fs_fat_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_fat_guards_mcdc",
        .root_source = "storage/tests/ra8_fs_fat_guards_mcdc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_fat_lfn_cov",
        .root_source = "storage/tests/ra8_fs_fat_lfn_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_fs_fat_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_fat_lfn_mcdc",
        .root_source = "storage/tests/ra8_fs_fat_lfn_mcdc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_fs.h"
        \\#include "ra8_fs_fat_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_fat_mcdc",
        .root_source = "storage/tests/ra8_fs_fat_mcdc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_fat_mount_cov",
        .root_source = "storage/tests/ra8_fs_fat_mount_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "fs_fat_mount_test_util.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_fat_name_cov",
        .root_source = "storage/tests/ra8_fs_fat_name_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_fs_fat_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_fat_name_mcdc",
        .root_source = "storage/tests/ra8_fs_fat_name_mcdc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_fs.h"
        \\#include "ra8_fs_fat_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_fat_truncate",
        .root_source = "storage/tests/ra8_fs_fat_truncate_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_fs_meta.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_fat_variants",
        .root_source = "storage/tests/ra8_fs_fat_variants_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_format",
        .root_source = "storage/tests/ra8_fs_format_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "test_ra8_fs_format_fixture.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_format_exfat",
        .root_source = "storage/tests/ra8_fs_format_exfat_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "test_ra8_fs_format_fixture.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_label",
        .root_source = "storage/tests/ra8_fs_label_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_fs_meta.h"
        \\#include "test_ra8_fs_format_fixture.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_large_media",
        .root_source = "storage/tests/ra8_fs_large_media_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "fs_sparse_backend_test_util.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_lfn",
        .root_source = "storage/tests/ra8_fs_lfn_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_lfn_erase",
        .root_source = "storage/tests/ra8_fs_lfn_erase_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "fs_lfn_write_test_util.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_lfn_write",
        .root_source = "storage/tests/ra8_fs_lfn_write_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "fs_lfn_write_test_util.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_lfn_write_cov",
        .root_source = "storage/tests/ra8_fs_lfn_write_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "fs_lfn_write_test_util.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_lfn_write_mcdc",
        .root_source = "storage/tests/ra8_fs_lfn_write_mcdc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_fs_fat_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_lock",
        .root_source = "storage/tests/ra8_fs_lock_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_meta_cov",
        .root_source = "storage/tests/ra8_fs_meta_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_fs_meta.h"
        \\#include "test_ra8_fs_format_fixture.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_mkdir",
        .root_source = "storage/tests/ra8_fs_mkdir_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_mount_partition",
        .root_source = "storage/tests/ra8_fs_mount_partition_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "fs_fat_mount_test_util.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_mount_reuse",
        .root_source = "storage/tests/ra8_fs_mount_reuse_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "test_ra8_fs_format_fixture.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_rmdir",
        .root_source = "storage/tests/ra8_fs_rmdir_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "fs_fat_dir_test_util.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_space",
        .root_source = "storage/tests/ra8_fs_space_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_fs_meta.h"
        \\#include "test_ra8_fs_format_fixture.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_stat",
        .root_source = "storage/tests/ra8_fs_stat_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "test_ra8_fs_format_fixture.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_timestamps",
        .root_source = "storage/tests/ra8_fs_timestamps_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "fs_fat_dir_test_util.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_timestamps_exfat",
        .root_source = "storage/tests/ra8_fs_timestamps_exfat_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "fs_fat_dir_test_util.h"
        \\
        ,
    },
};

pub fn wireStorageSuites(b: *std.Build, ctx: special.SpecialContext) usize {
    return storage_tests.wireSpecList(b, ctx, &specs, "stor2");
}
