// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig misc test suites (part 1b: c-elc).

const std = @import("std");
const special = @import("special_tests.zig");
const part1a = @import("misc_part1_a_tests.zig");

const specs_b = [_]part1a.MiscSpec{
    .{
        .name = "test_ra8_bscan",
        .root_source = "misc/tests/ra8_bscan_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_bscan.h"
        \\#include "ra8_bscan_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_cac",
        .root_source = "misc/tests/ra8_cac_test.zig",
        .headers =
        \\#include "ra8_cac.h"
        \\#include "ra8_cac_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_cache",
        .root_source = "misc/tests/ra8_cache_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_cache.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_calloc_guard",
        .root_source = "misc/tests/ra8_calloc_guard_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\
        ,
    },
    .{
        .name = "test_ra8_camera",
        .root_source = "misc/tests/ra8_camera_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_camera.h"
        \\#include "ra8_camera_codec_jpeg_sw.h"
        \\#include "ra8_camera_codec_passthrough.h"
        \\#include "ra8_camera_internal.h"
        \\#include "ra8_camera_source_ceu.h"
        \\#include "ra8_camera_source_ceu_private.h"
        \\#include "ra8_camera_source_memory.h"
        \\#include "ra8_camera_stream.h"
        \\#include "ra8_ceu_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_io_stream.h"
        \\#include "ra8_io_stream_ram.h"
        \\#include "ra8_jpeg_sw.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_camera_stop",
        .root_source = "misc/tests/ra8_camera_stop_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_camera.h"
        \\#include "ra8_camera_internal.h"
        \\#include "ra8_camera_source_ceu.h"
        \\#include "ra8_camera_source_memory.h"
        \\#include "ra8_ceu.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_ceu_capture",
        .root_source = "misc/tests/ra8_ceu_capture_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_ceu.h"
        \\#include "ra8_ceu_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_ceu_config",
        .root_source = "misc/tests/ra8_ceu_config_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_ceu.h"
        \\#include "ra8_ceu_regs.h"
        \\#include "ra8_cgc.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_gpio_constants.h"
        \\#include "ra8_gpt_regs.h"
        \\#include "ra8_i2c.h"
        \\#include "ra8_i2c_regs.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_pfs_regs.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\#include "ra8_port_regs.h"
        \\#include "ra8_time.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_ceu_cov",
        .root_source = "misc/tests/ra8_ceu_cov_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_camera.h"
        \\#include "ra8_camera_internal.h"
        \\#include "ra8_camera_source_ceu.h"
        \\#include "ra8_camera_source_ceu_private.h"
        \\#include "ra8_ceu.h"
        \\#include "ra8_ceu_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_check",
        .root_source = "misc/tests/ra8_check_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_check.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_check_return_guards",
        .root_source = "misc/tests/ra8_check_return_guards_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_check.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_cnecc",
        .root_source = "misc/tests/ra8_cnecc_test.zig",
        .headers =
        \\#include "ra8_cnecc.h"
        \\#include "ra8_cnecc_regs.h"
        \\#include "ra8_elc_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_irq.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_isr.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_mstp_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_cnecc_cov",
        .root_source = "misc/tests/ra8_cnecc_cov_test.zig",
        .headers =
        \\#include "ra8_board_memmap.h"
        \\#include "ra8_cnecc.h"
        \\#include "ra8_cnecc_regs.h"
        \\#include "ra8_elc_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_irq.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_isr.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_cnecc_isr",
        .root_source = "misc/tests/ra8_cnecc_isr_test.zig",
        .headers =
        \\#include "ra8_cnecc.h"
        \\#include "ra8_cnecc_regs.h"
        \\#include "ra8_elc_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_irq.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_isr.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_crashlog",
        .root_source = "misc/tests/ra8_crashlog_test.zig",
        .headers =
        \\#include <setjmp.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_crashlog.h"
        \\#include "ra8_crashlog_internal.h"
        \\#include "ra8_exception.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_crc",
        .root_source = "misc/tests/ra8_crc_test.zig",
        .headers =
        \\#include "ra8_crc.h"
        \\#include "ra8_crc_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_decomp_limits",
        .root_source = "misc/tests/ra8_decomp_limits_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_decomp_limits.h"
        \\#include "ra8_err.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_decomp_retrofit",
        .root_source = "misc/tests/ra8_decomp_retrofit_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "comic.h"
        \\#include "epub.h"
        \\#include "ra8_decomp_limits.h"
        \\#include "ra8_err.h"
        \\#include "ra8_attributes.h"
        \\#include "miniz.h"
        \\#include "epub_internal.h"
        \\
        ,
        .needs_miniz_patch = true,
    },
    .{
        .name = "test_ra8_devcfg",
        .root_source = "misc/tests/ra8_devcfg_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_devcfg.h"
        \\#include "ra8_err.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_dfu_antirollback",
        .root_source = "misc/tests/ra8_dfu_antirollback_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_dfu_antirollback.h"
        \\#include "ra8_err.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_dfu_boot",
        .root_source = "misc/tests/ra8_dfu_boot_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_dfu.h"
        \\#include "ra8_err.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_dfu_launch",
        .root_source = "misc/tests/ra8_dfu_launch_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include <stdio.h>
        \\#include "ra8_dfu.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_dfu_program",
        .root_source = "misc/tests/ra8_dfu_program_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "../../../libs/ra8_update/inc/ra8_bundle.h"
        \\#include "ra8_dfu.h"
        \\#include "ra8_dfu_internal.h"
        \\#include "ra8_err.h"
        \\#include "ra8_flash_regs.h"
        \\
        ,
        .extra_include_dirs = &.{"../libs/ra8_update/inc"},
    },
    .{
        .name = "test_ra8_doc",
        .root_source = "misc/tests/ra8_doc_test.zig",
        .headers =
        \\#include "ra8_doc.h"
        \\#include "ra8_doc_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_doc_window",
        .root_source = "misc/tests/ra8_doc_window_test.zig",
        .headers =
        \\#include "ra8_doc.h"
        \\#include "ra8_doc_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_dotf",
        .root_source = "misc/tests/ra8_dotf_test.zig",
        .headers =
        \\#include "ra8_dotf.h"
        \\#include "ra8_dotf_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_dotf_ctrl",
        .root_source = "misc/tests/ra8_dotf_ctrl_test.zig",
        .headers =
        \\#include "ra8_dotf.h"
        \\#include "ra8_dotf_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_drw",
        .root_source = "misc/tests/ra8_drw_test.zig",
        .headers =
        \\#include "ra8_board_memmap.h"
        \\#include "ra8_drw.h"
        \\#include "ra8_drw_internal.h"
        \\#include "ra8_drw_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_drw_mve",
        .root_source = "misc/tests/ra8_drw_mve_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_board_memmap.h"
        \\#include "ra8_drw.h"
        \\#include "ra8_drw_mve.h"
        \\#include "ra8_drw_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_drw_render",
        .root_source = "misc/tests/ra8_drw_render_test.zig",
        .headers =
        \\#include "ra8_attributes.h"
        \\#include "ra8_board_memmap.h"
        \\#include "ra8_drw.h"
        \\#include "ra8_drw_dlist.h"
        \\#include "ra8_drw_internal.h"
        \\#include "ra8_drw_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_dtc",
        .root_source = "misc/tests/ra8_dtc_test.zig",
        .headers =
        \\#include "ra8_dtc.h"
        \\#include "ra8_dtc_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_isr.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_dual_core_cov",
        .root_source = "misc/tests/ra8_dual_core_cov_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_dual_core.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_elc",
        .root_source = "misc/tests/ra8_elc_test.zig",
        .headers =
        \\#include "ra8_elc.h"
        \\#include "ra8_elc_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
};

pub fn wireMiscPart1B(b: *std.Build, ctx: special.SpecialContext) usize {
    return part1a.wireMiscSpecs(b, ctx, &specs_b, "misc_p1b");
}
