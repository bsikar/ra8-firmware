// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig `storage` test suites ported from C (`RA8FW-1567`, part 3).

const std = @import("std");
const storage_tests = @import("storage_tests.zig");
const special = @import("special_tests.zig");

const SuiteSpec = storage_tests.SuiteSpec;

const specs = [_]SuiteSpec{
    .{
        .name = "test_ra8_fs_truncate_err",
        .root_source = "storage/tests/ra8_fs_truncate_err_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_fs_meta.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_unicode_exfat",
        .root_source = "storage/tests/ra8_fs_unicode_exfat_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "fs_fat_exfat_mutate_test_util.h"
        \\#include "fs_unicode_exfat_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_fs_fat_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_unicode_exfat_cov",
        .root_source = "storage/tests/ra8_fs_unicode_exfat_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "fs_fat_exfat_mutate_test_util.h"
        \\#include "fs_unicode_exfat_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_fs_fat_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_unicode_exfat_dirs",
        .root_source = "storage/tests/ra8_fs_unicode_exfat_dirs_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "fs_exfat_dir_test_util.h"
        \\#include "fs_unicode_exfat_test_util.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_unicode_names",
        .root_source = "storage/tests/ra8_fs_unicode_names_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "fs_lfn_write_test_util.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_test_file.h"
        \\#include "ra8_test_file_posix.h"
        \\#include "ra8_test_output.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_utf",
        .root_source = "storage/tests/ra8_fs_utf_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_fs_fat_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fs_utime",
        .root_source = "storage/tests/ra8_fs_utime_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_fs_meta.h"
        \\#include "test_ra8_fs_format_fixture.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_ftl_mount",
        .root_source = "storage/tests/ra8_ftl_mount_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_ftl.h"
        \\#include "ra8_io_blockdev.h"
        \\#include "ra8_io_blockdev_backend.h"
        \\#include "ra8_log.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_io_blockdev",
        .root_source = "storage/tests/ra8_io_blockdev_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_io_blockdev.h"
        \\#include "ra8_io_blockdev_backend.h"
        \\#include "ra8_io_blockdev_ram.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_io_blockdev_backends",
        .root_source = "storage/tests/ra8_io_blockdev_backends_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_fake_xspi_flash.h"
        \\#include "ra8_flash_regs.h"
        \\#include "ra8_io_blockdev.h"
        \\#include "ra8_io_blockdev_mram.h"
        \\#include "ra8_io_blockdev_ram.h"
        \\#include "ra8_io_blockdev_sdhi.h"
        \\#include "ra8_io_blockdev_sdram.h"
        \\#include "ra8_io_blockdev_sdspi.h"
        \\#include "ra8_io_blockdev_xspi.h"
        \\#include "ra8_ospi_regs.h"
        \\#include "ra8_xspi.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_io_blockdev_cache",
        .root_source = "storage/tests/ra8_io_blockdev_cache_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_io_blockdev.h"
        \\#include "ra8_io_blockdev_cache.h"
        \\#include "ra8_io_blockdev_ram.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_io_blockdev_sdhi_cov",
        .root_source = "storage/tests/ra8_io_blockdev_sdhi_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_io_blockdev.h"
        \\#include "ra8_io_blockdev_sdhi.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_sdcard.h"
        \\#include "ra8_sdhi_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_io_blockdev_sdspi_cov",
        .root_source = "storage/tests/ra8_io_blockdev_sdspi_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_io_blockdev.h"
        \\#include "ra8_io_blockdev_sdspi.h"
        \\#include "ra8_sdmmc_spi.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_io_blockdev_usbmsc",
        .root_source = "storage/tests/ra8_io_blockdev_usbmsc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_hal_internal.h"
        \\#include "ra8_io_blockdev.h"
        \\#include "ra8_io_blockdev_backend.h"
        \\#include "ra8_io_blockdev_usbmsc.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_hmsc.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_io_blockdev_vsource",
        .root_source = "storage/tests/ra8_io_blockdev_vsource_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_io_blockdev.h"
        \\#include "ra8_io_blockdev_ram.h"
        \\#include "ra8_io_blockdev_vsource.h"
        \\#include "ra8_vsource.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_io_blockdev_xspi_cov",
        .root_source = "storage/tests/ra8_io_blockdev_xspi_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_fake_xspi_flash.h"
        \\#include "ra8_io_blockdev.h"
        \\#include "ra8_io_blockdev_xspi.h"
        \\#include "ra8_ospi_regs.h"
        \\#include "ra8_xspi.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_io_fsfmt",
        .root_source = "storage/tests/ra8_io_fsfmt_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_io_blockdev.h"
        \\#include "ra8_io_blockdev_ram.h"
        \\#include "ra8_io_fsfmt.h"
        \\#include "ra8_io_vfs.h"
        \\#include "ra8_log.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_io_fsfmt_cov",
        .root_source = "storage/tests/ra8_io_fsfmt_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_io_fsfmt.h"
        \\#include "ra8_log.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_io_vfs",
        .root_source = "storage/tests/ra8_io_vfs_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_io_blockdev.h"
        \\#include "ra8_io_blockdev_ram.h"
        \\#include "ra8_io_fsfmt.h"
        \\#include "ra8_io_vfs.h"
        \\#include "ra8_io_vfs_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_io_vfs_init_slot",
        .root_source = "storage/tests/ra8_io_vfs_init_slot_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_io_fsfmt.h"
        \\#include "ra8_io_vfs.h"
        \\#include "ra8_io_vfs_internal.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_sdcard",
        .root_source = "storage/tests/ra8_sdcard_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_sdcard.h"
        \\#include "ra8_sdhi.h"
        \\#include "ra8_sdhi_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_sdcard_cov",
        .root_source = "storage/tests/ra8_sdcard_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_sdcard.h"
        \\#include "ra8_sdhi.h"
        \\#include "ra8_sdhi_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_sdmmc_spi",
        .root_source = "storage/tests/ra8_sdmmc_spi_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_log.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\#include "ra8_sci_regs.h"
        \\#include "ra8_sdmmc_spi.h"
        \\#include "sdmmc_spi_test_util.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_sdmmc_spi_read",
        .root_source = "storage/tests/ra8_sdmmc_spi_read_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_log.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\#include "ra8_sci_regs.h"
        \\#include "ra8_sdmmc_spi.h"
        \\#include "sdmmc_spi_test_util.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_sdmmc_spi_write",
        .root_source = "storage/tests/ra8_sdmmc_spi_write_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_log.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\#include "ra8_sci_regs.h"
        \\#include "ra8_sdmmc_spi.h"
        \\#include "sdmmc_spi_test_util.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_sdramc",
        .root_source = "storage/tests/ra8_sdramc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_sdramc.h"
        \\#include "ra8_sdramc_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_sdramc_selfrefresh",
        .root_source = "storage/tests/ra8_sdramc_selfrefresh_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_gpio_constants.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\#include "ra8_port_utils.h"
        \\#include "ra8_sdramc.h"
        \\#include "ra8_sdramc_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_sram",
        .root_source = "storage/tests/ra8_sram_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_sram.h"
        \\#include "ra8_sram_regs.h"
        \\#include "ra8_system_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_sram_ecc",
        .root_source = "storage/tests/ra8_sram_ecc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_sram.h"
        \\#include "ra8_sram_regs.h"
        \\
        ,
    },
};

pub fn wireStorageSuites(b: *std.Build, ctx: special.SpecialContext) usize {
    return storage_tests.wireSpecList(b, ctx, &specs, "stor3");
}
