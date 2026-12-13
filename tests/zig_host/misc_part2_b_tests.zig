// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig misc test suites (part 2b).

const std = @import("std");
const special = @import("special_tests.zig");
const part2a = @import("misc_part2_a_tests.zig");

const specs_b = [_]part2a.MiscSpec{
    .{
        .name = "test_ra8_flash",
        .root_source = "misc/tests/ra8_flash_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "flash_test_util.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_flash.h"
        \\#include "ra8_flash_internal.h"
        \\#include "ra8_flash_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_flash_config_cov",
        .root_source = "misc/tests/ra8_flash_config_cov_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include <sys/mman.h>
        \\#include <unistd.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_flash.h"
        \\#include "ra8_flash_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_flash_edge_cases",
        .root_source = "misc/tests/ra8_flash_edge_cases_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_flash.h"
        \\#include "ra8_flash_internal.h"
        \\#include "ra8_flash_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_flash_extra",
        .root_source = "misc/tests/ra8_flash_extra_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "flash_test_util.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_flash.h"
        \\#include "ra8_flash_internal.h"
        \\#include "ra8_flash_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_flash_irq_cov",
        .root_source = "misc/tests/ra8_flash_irq_cov_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_flash.h"
        \\#include "ra8_flash_regs.h"
        \\#include "ra8_log.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_flash_ops",
        .root_source = "misc/tests/ra8_flash_ops_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "flash_test_util.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_flash.h"
        \\#include "ra8_flash_internal.h"
        \\#include "ra8_flash_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_host",
        .root_source = "misc/tests/ra8_host_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include <unistd.h>
        \\#include "ra8_arena.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_host.h"
        \\#include "ra8_io_stream.h"
        \\
        ,
        .extra_include_dirs = &.{ "../port/posix/inc", "../port/posix/src" },
        .extra_c_sources = &.{ "../port/posix/src/ra8_host.c", "../port/posix/src/ra8_io_stream_posix.c", "../port/posix/src/fw_if_fs_posix.c", "../port/posix/src/fw_if_fs_posix_bind.c", "../port/posix/src/fw_if_fs_posix_common.c", "../port/posix/src/fw_if_fs_posix_stream.c" },
        .is_host = true,
    },
    .{
        .name = "test_ra8_imgdec",
        .root_source = "misc/tests/ra8_imgdec_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include "ra8_arena.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_imgdec.h"
        \\#include "ra8_imgdec_backend.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_imgdec_dims",
        .root_source = "misc/tests/ra8_imgdec_dims_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_imgdec.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_imgdec_mux",
        .root_source = "misc/tests/ra8_imgdec_mux_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_imgdec.h"
        \\#include "ra8_imgdec_backend.h"
        \\#include "ra8_imgdec_mux.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_imgdec_mux_carve",
        .root_source = "misc/tests/ra8_imgdec_mux_carve_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_arena.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_imgdec.h"
        \\#include "ra8_imgdec_backend.h"
        \\#include "ra8_imgdec_mux.h"
        \\#include "ra8_imgdec_scratch.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_imgdec_mux_probe",
        .root_source = "misc/tests/ra8_imgdec_mux_probe_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_imgdec.h"
        \\#include "ra8_imgdec_backend.h"
        \\#include "ra8_imgdec_mux.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_imgdec_name",
        .root_source = "misc/tests/ra8_imgdec_name_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_imgdec.h"
        \\#include "ra8_imgdec_name.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_imgdec_probe",
        .root_source = "misc/tests/ra8_imgdec_probe_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_imgdec.h"
        \\#include "ra8_imgdec_backend.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_imgdec_scratch",
        .root_source = "misc/tests/ra8_imgdec_scratch_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_imgdec_scratch.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_imgdec_scratch_carve",
        .root_source = "misc/tests/ra8_imgdec_scratch_carve_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_arena.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_imgdec_scratch.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_imgdec_sniff",
        .root_source = "misc/tests/ra8_imgdec_sniff_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_arena.h"
        \\#include "ra8_err.h"
        \\#include "ra8_imgdec.h"
        \\#include "ra8_imgdec_backend.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_io_i2c_bus",
        .root_source = "misc/tests/ra8_io_i2c_bus_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_i2c.h"
        \\#include "ra8_i2c_bus_ops.h"
        \\#include "ra8_i2c_regs.h"
        \\#include "ra8_i3c.h"
        \\#include "ra8_i3c_i2c_regs.h"
        \\#include "ra8_io_i2c_bus.h"
        \\#include "ra8_io_i2c_bus_i3c_compat.h"
        \\#include "ra8_io_i2c_bus_riic.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_io_spi_bus",
        .root_source = "misc/tests/ra8_io_spi_bus_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_io_spi_bus.h"
        \\#include "ra8_io_spi_bus_sci_spi.h"
        \\#include "ra8_io_spi_bus_spi_b.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_sci_regs.h"
        \\#include "ra8_sci_spi.h"
        \\#include "ra8_spi.h"
        \\#include "ra8_spi_bus_ops.h"
        \\#include "ra8_spi_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_lvd",
        .root_source = "misc/tests/ra8_lvd_test.zig",
        .headers =
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_lvd.h"
        \\#include "ra8_lvd_internal.h"
        \\#include "ra8_lvd_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_lvd_ctrl",
        .root_source = "misc/tests/ra8_lvd_ctrl_test.zig",
        .headers =
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_lvd.h"
        \\#include "ra8_lvd_internal.h"
        \\#include "ra8_lvd_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_mpc",
        .root_source = "misc/tests/ra8_mpc_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mpc.h"
        \\#include "ra8_pfs_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_net_urlguard",
        .root_source = "misc/tests/ra8_net_urlguard_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_net_urlguard.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_npu_quant",
        .root_source = "misc/tests/ra8_npu_quant_test.zig",
        .headers =
        \\#include "ra8_err.h"
        \\#include "ra8_npu_quant.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_path",
        .root_source = "misc/tests/ra8_path_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_err.h"
        \\#include "ra8_path.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_port_constants",
        .root_source = "misc/tests/ra8_port_constants_test.zig",
        .headers =
        \\#include "ra8_port_constants.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_riic_peripheral",
        .root_source = "misc/tests/ra8_riic_peripheral_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_i2c.h"
        \\#include "ra8_i2c_internal.h"
        \\#include "ra8_i2c_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_smbus",
        .root_source = "misc/tests/ra8_smbus_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_i2c_bus_ops.h"
        \\#include "ra8_i3c.h"
        \\#include "ra8_i3c_i2c.h"
        \\#include "ra8_i3c_i2c_regs.h"
        \\#include "ra8_io_i2c_bus.h"
        \\#include "ra8_io_i2c_bus_i3c_compat.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_smbus.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_smbus_cov",
        .root_source = "misc/tests/ra8_smbus_cov_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_i2c_bus_ops.h"
        \\#include "ra8_i3c.h"
        \\#include "ra8_i3c_i2c.h"
        \\#include "ra8_i3c_i2c_regs.h"
        \\#include "ra8_io_i2c_bus.h"
        \\#include "ra8_io_i2c_bus_i3c_compat.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_smbus.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_ssie",
        .root_source = "misc/tests/ra8_ssie_test.zig",
        .headers =
        \\#include "ra8_dmac.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_ssie.h"
        \\#include "ra8_ssie_regs.h"
        \\#include "ssie_test_util.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_ssie_io",
        .root_source = "misc/tests/ra8_ssie_io_test.zig",
        .headers =
        \\#include "ra8_dmac.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_ssie.h"
        \\#include "ra8_ssie_regs.h"
        \\#include "ssie_test_util.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_ssie_mcdc",
        .root_source = "misc/tests/ra8_ssie_mcdc_test.zig",
        .headers =
        \\#include "ra8_dmac.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_ssie.h"
        \\#include "ra8_ssie_regs.h"
        \\#include "ssie_test_util.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_ulpt",
        .root_source = "misc/tests/ra8_ulpt_test.zig",
        .headers =
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_ulpt.h"
        \\#include "ra8_ulpt_regs.h"
        \\
        ,
    },
};

pub fn wireMiscPart2B(b: *std.Build, ctx: special.SpecialContext) usize {
    return part2a.wireMiscSpecs(b, ctx, &specs_b, "misc_p2b");
}
