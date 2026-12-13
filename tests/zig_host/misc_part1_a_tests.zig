// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig misc test suites (part 1: a-elc).

const std = @import("std");
const Translator = @import("translate_c").Translator;
const paths = @import("paths.zig");
const special = @import("special_tests.zig");

pub const ra8p1_wrap_symbols = [_][]const u8{
    "ra8_cgc_get_clock_hz",
    "ra8_gpio_output_init",
    "ra8_gpio_input_init",
    "ra8_gpio_write",
    "ra8_gpio_toggle",
    "ra8_gpio_read",
    "ra8_icu_configure_irq_pin",
    "ra8_isr_register",
    "ra8_pfs_route_peripheral",
    "ra8_sci_init",
    "ra8_sci_write_polling",
    "ra8_sci_getc_polling",
    "ra8_sci_flush",
};

pub const MiscSpec = struct {
    name: []const u8,
    root_source: []const u8,
    headers: []const u8 = "",
    needs_c: bool = true,
    needs_miniz_patch: bool = false,
    extra_include_dirs: []const []const u8 = &.{},
    extra_c_sources: []const []const u8 = &.{},
    needs_ra8p1_prefixed: bool = false,
    is_posix_raw: bool = false,
    wrap_symbols: []const []const u8 = &.{},
};

const specs_a = [_]MiscSpec{
    .{
        .name = "test_adc",
        .root_source = "misc/tests/adc_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_adc.h"
        \\#include "ra8_adc_b_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_fw_if_fs",
        .root_source = "misc/tests/fw_if_fs_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include <unistd.h>
        \\#include "fw_if_fs.h"
        \\#include "fw_if_fs_backend.h"
        \\#include "fw_if_fs_contract_test.h"
        \\#include "fw_if_fs_cursor_test.h"
        \\#include "fw_if_fs_posix.h"
        \\#include "fw_if_fs_posix_test_cases.h"
        \\#include "fw_if_fs_ra8_vfs.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_io_blockdev.h"
        \\#include "ra8_io_blockdev_ram.h"
        \\#include "ra8_io_vfs.h"
        \\#include <fcntl.h>
        \\#include <stdio.h>
        \\#include <sys/stat.h>
        \\#include "fw_if_fs_posix_internal.h"
        \\#include "fw_if_fs_posix_root_test.h"
        \\
        ,
        .extra_include_dirs = &.{ "misc/inc", "../libs/if/inc", "../libs/if_ra8_vfs/inc", "../port/posix/inc", "../port/posix/src" },
    },
    .{
        .name = "test_fw_if_fs_posix_raw",
        .root_source = "misc/tests/fw_if_fs_posix_raw_test.zig",
        .headers =
        \\#include <errno.h>
        \\#include <fcntl.h>
        \\#include <stdint.h>
        \\#include <stdlib.h>
        \\#include <string.h>
        \\#include <sys/stat.h>
        \\#include <unistd.h>
        \\#include "fw_if_fs.h"
        \\#include "fw_if_fs_backend.h"
        \\#include "fw_if_fs_posix.h"
        \\#include "fw_if_fs_posix_internal.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\
        ,
        .extra_include_dirs = &.{ "../libs/if/inc", "../port/posix/inc", "../port/posix/src" },
        .is_posix_raw = true,
    },
    .{
        .name = "test_fw_os",
        .root_source = "misc/tests/fw_os_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fw_os.h"
        \\#include "fw_os_host_test.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\
        ,
        .extra_include_dirs = &.{"../libs/if/inc"},
    },
    .{
        .name = "test_fw_os_threadx",
        .root_source = "misc/tests/fw_os_threadx_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stdint.h>
        \\#include "fw_os_threadx.h"
        \\#include "ra8_err.h"
        \\
        ,
    },
    .{
        .name = "test_lx_nor_driver_ra8_xspi",
        .root_source = "misc/tests/lx_nor_driver_ra8_xspi_test.zig",
        .needs_c = false,
    },
    .{
        .name = "test_mcdc_hal",
        .root_source = "misc/tests/mcdc_hal_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_gfx.h"
        \\#include "ra8_i2c.h"
        \\#include "ra8_i2c_internal.h"
        \\#include "ra8_i2c_regs.h"
        \\#include "ra8_jpeg_sw.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_mem_ecc",
        .root_source = "misc/tests/mem_ecc_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_sram.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_acmphs",
        .root_source = "misc/tests/ra8_acmphs_test.zig",
        .headers =
        \\#include "ra8_acmphs.h"
        \\#include "ra8_acmphs_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_port_constants.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_agt",
        .root_source = "misc/tests/ra8_agt_test.zig",
        .headers =
        \\#include "ra8_agt.h"
        \\#include "ra8_agt_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_appimg",
        .root_source = "misc/tests/ra8_appimg_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_appimg.h"
        \\#include "ra8_err.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_appimg_verify",
        .root_source = "misc/tests/ra8_appimg_verify_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_appimg.h"
        \\#include "ra8_appimg_verify.h"
        \\#include "ra8_err.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_arena",
        .root_source = "misc/tests/ra8_arena_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_arena.h"
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_log.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_bit_constants",
        .root_source = "misc/tests/ra8_bit_constants_test.zig",
        .headers =
        \\#include "ra8_bit_constants.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_bkup",
        .root_source = "misc/tests/ra8_bkup_test.zig",
        .headers =
        \\#include "ra8_bkup.h"
        \\#include "ra8_bkup_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_bkup_tamper",
        .root_source = "misc/tests/ra8_bkup_tamper_test.zig",
        .headers =
        \\#include "ra8_bkup.h"
        \\#include "ra8_bkup_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_ble",
        .root_source = "misc/tests/ra8_ble_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_ble.h"
        \\#include "ra8_ble_internal.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_board_ek_ra8d2",
        .root_source = "misc/tests/ra8_board_ek_ra8d2_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_cgc.h"
        \\#include "ra8_err.h"
        \\#include "ra8_ether_regs.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\#include "ra8_port_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_board_ek_ra8d2_bringup",
        .root_source = "misc/tests/ra8_board_ek_ra8d2_bringup_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\#include "ra8_system_regs.h"
        \\#include "ra8_time.h"
        \\#include "ra8_time_constants.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_board_ek_ra8d2_camera_mode",
        .root_source = "misc/tests/ra8_board_ek_ra8d2_camera_mode_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_board_ek_ra8d2_camera_mode.h"
        \\#include "ra8_ceu.h"
        \\#include "ra8_err.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_board_ek_ra8d2_camera_seam",
        .root_source = "misc/tests/ra8_board_ek_ra8d2_camera_seam_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_i2c.h"
        \\#include "ra8_i2c_bus_ops.h"
        \\#include "ra8_i2c_regs.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_ov5640.h"
        \\#include "ra8_pin_validator.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_board_ek_ra8d2_clock_profile",
        .root_source = "misc/tests/ra8_board_ek_ra8d2_clock_profile_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "fw_if_clock.h"
        \\#include "ra8_board_ek_ra8d2_clock_profile.h"
        \\#include "ra8_err.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_board_ek_ra8d2_comms_cov",
        .root_source = "misc/tests/ra8_board_ek_ra8d2_comms_cov_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_cgc.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mipi_phy_regs.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_mstp_regs.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\#include "ra8_sci_regs.h"
        \\#include "ra8_system_regs.h"
        \\#include "ra8_time_constants.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_board_ek_ra8d2_console_stream",
        .root_source = "misc/tests/ra8_board_ek_ra8d2_console_stream_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_board_ek_ra8d2_console_stream.h"
        \\#include "ra8_cgc.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_io_stream.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_sci_regs.h"
        \\#include "ra8_system_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_board_ek_ra8d2_cov",
        .root_source = "misc/tests/ra8_board_ek_ra8d2_cov_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_pdm.h"
        \\#include "ra8_pdm_regs.h"
        \\#include "ra8_pfs_regs.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_board_ek_ra8d2_dualcore",
        .root_source = "misc/tests/ra8_board_ek_ra8d2_dualcore_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_err.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_board_ek_ra8d2_ethernet_cov",
        .root_source = "misc/tests/ra8_board_ek_ra8d2_ethernet_cov_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_board_ek_ra8d2_internal.h"
        \\#include "ra8_err.h"
        \\#include "ra8_etha_regs.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_mstp_regs.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_board_ek_ra8d2_gpt_profile",
        .root_source = "misc/tests/ra8_board_ek_ra8d2_gpt_profile_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "fw_if_pwm.h"
        \\#include "fw_if_timer.h"
        \\#include "ra8_board_ek_ra8d2_connectors.h"
        \\#include "ra8_board_ek_ra8d2_gpt_profile.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_gpio_constants.h"
        \\#include "ra8_gpt.h"
        \\#include "ra8_gpt_regs.h"
        \\#include "ra8_pfs_regs.h"
        \\#include "ra8_pin_validator.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_board_ek_ra8d2_io_expander_sw4",
        .root_source = "misc/tests/ra8_board_ek_ra8d2_io_expander_sw4_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_i2c_regs.h"
        \\#include "ra8_pin_validator.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_board_ek_ra8d2_panel",
        .root_source = "misc/tests/ra8_board_ek_ra8d2_panel_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_panel.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_board_ek_ra8d2_touch",
        .root_source = "misc/tests/ra8_board_ek_ra8d2_touch_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_board_ek_ra8d2_touch.h"
        \\#include "ra8_cgc.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp_regs.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_system_regs.h"
        \\#include "ra8_touch.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_board_ek_ra8d2_usb_port",
        .root_source = "misc/tests/ra8_board_ek_ra8d2_usb_port_test.zig",
        .headers =
        \\#include <stdint.h>
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_gpio_constants.h"
        \\#include "ra8_pfs_regs.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\#include "ra8_port_utils.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_board_ra8p1_cov",
        .root_source = "misc/tests/ra8_board_ra8p1_cov_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_attributes.h"
        \\#define k_ra8_board_name k_ra8p1_test_board_name
        \\#define k_ra8_board_doc_rev k_ra8p1_test_board_doc_rev
        \\#define k_ra8_board_mcu k_ra8p1_test_board_mcu
        \\#define ra8_board_get_info ra8p1_test_board_get_info
        \\#define ra8_board_led_pin ra8p1_test_board_led_pin
        \\#define ra8_board_led_init ra8p1_test_board_led_init
        \\#define ra8_board_led_on ra8p1_test_board_led_on
        \\#define ra8_board_led_off ra8p1_test_board_led_off
        \\#define ra8_board_led_toggle ra8p1_test_board_led_toggle
        \\#define ra8_board_sw_pin ra8p1_test_board_sw_pin
        \\#define ra8_board_sw_init ra8p1_test_board_sw_init
        \\#define ra8_board_sw_read ra8p1_test_board_sw_read
        \\#define ra8_board_sw_attach_irq ra8p1_test_board_sw_attach_irq
        \\#define ra8_board_uart_console_init ra8p1_test_board_uart_console_init
        \\#define ra8_board_uart_console_write ra8p1_test_board_uart_console_write
        \\#define ra8_board_uart_console_read ra8p1_test_board_uart_console_read
        \\#define ra8_board_uart_console_flush ra8p1_test_board_uart_console_flush
        \\#include "ra8_board_ra8p1.h"
        \\#include "ra8_cgc.h"
        \\#include "ra8_device.h"
        \\#include "ra8_elc_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_gpio_constants.h"
        \\#include "ra8_icu.h"
        \\#include "ra8_isr.h"
        \\#include "ra8_port_utils.h"
        \\#include "ra8_sci.h"
        \\
        ,
        .extra_include_dirs = &.{"../libs/ra8_board_ra8p1/inc"},
        .needs_ra8p1_prefixed = true,
        .wrap_symbols = &ra8p1_wrap_symbols,
    },
};

pub fn wireMiscSpecs(
    b: *std.Build,
    ctx: special.SpecialContext,
    specs: []const MiscSpec,
    group_prefix: []const u8,
) usize {
    var wanted_any = false;
    for (specs) |spec| {
        if (special.matchesAnySuite(ctx.suite, ctx.filter, spec.name, &.{"misc"})) {
            wanted_any = true;
            break;
        }
    }
    if (!wanted_any) return 0;

    const translate_c_dep = b.dependency("translate_c", .{});
    const wf = b.addWriteFiles();
    const patch_miniz = b.addSystemCommand(&.{ "sh", "-c", "{ echo '#ifndef RA8_PATCHED_MINIZ_H'; echo '#define RA8_PATCHED_MINIZ_H'; sed 's/#pragma once//g' \"$1\"; echo '#endif'; } > \"$2\"", "--" });
    patch_miniz.addFileArg(b.path("../apps/shared_libs/third_party/miniz/miniz.h"));
    const patched_miniz_h = patch_miniz.addOutputFileArg("miniz.h");
    const patched_miniz_dir = patched_miniz_h.dirname();

    var count: usize = 0;
    for (specs, 0..) |spec, idx| {
        if (!special.matchesAnySuite(ctx.suite, ctx.filter, spec.name, &.{"misc"})) continue;

        const mod = b.createModule(.{
            .root_source_file = b.path(spec.root_source),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        for (paths.test_shared_include_dirs) |dir| mod.addIncludePath(b.path(dir));
        for (spec.extra_include_dirs) |dir| mod.addIncludePath(b.path(dir));
        paths.addCommonIncludes(b, mod, ctx.bundle.esp_hosted);

        if (spec.needs_c) {
            const full_headers = b.fmt(
                \\#include <stdbool.h>
                \\#include <stddef.h>
                \\#include <stdint.h>
                \\{s}
            , .{spec.headers});
            const hdr_file = wf.add(b.fmt("{s}_{d}_{s}.h", .{ group_prefix, idx, spec.name }), full_headers);
            const t: Translator = .init(translate_c_dep, .{
                .c_source_file = hdr_file,
                .target = ctx.target,
                .optimize = ctx.c_optimize,
                .link_libc = true,
                .default_init = true,
            });
            t.defineCMacro("RA8_OFF_TARGET", "1");
            t.defineCMacro("UNIT_TEST", "1");
            t.defineCMacro("static_assert", "_Static_assert");
            t.defineCMacro("alignas", "_Alignas");
            t.defineCMacro("alignof", "_Alignof");
            t.defineCMacro("nullptr", "((void*)0)");
            if (std.mem.eql(u8, spec.name, "test_fw_if_fs") or spec.is_posix_raw) {
                t.defineCMacro("_GNU_SOURCE", "1");
                t.defineCMacro("RA8_POSIX_TEST", "1");
            }
            if (spec.is_posix_raw) {
                if (ctx.target.result.os.tag == .linux) {
                    t.defineCMacro("RA8_POSIX_CLOSE_WRAP_TEST", "1");
                }
            }
            if (spec.needs_miniz_patch) t.addIncludePath(patched_miniz_dir);
            for (paths.test_shared_include_dirs) |dir| t.addIncludePath(b.path(dir));
            for (spec.extra_include_dirs) |dir| t.addIncludePath(b.path(dir));
            for (paths.common_include_dirs) |dir| t.addIncludePath(b.path(dir));
            for (paths.esp_hosted_include_subdirs) |sub| t.addIncludePath(ctx.bundle.esp_hosted.path(sub));
            mod.addImport("c", t.mod);
        }

        const c_flags: []const []const u8 = if (spec.is_posix_raw)
            (if (ctx.target.result.os.tag == .linux)
                &.{ "-std=gnu23", "-DRA8_OFF_TARGET", "-DUNIT_TEST", "-DRA8_POSIX_TEST", "-DRA8_POSIX_CLOSE_WRAP_TEST", "-Wall", "-Wextra", "-Werror" }
            else
                &.{ "-std=gnu23", "-DRA8_OFF_TARGET", "-DUNIT_TEST", "-DRA8_POSIX_TEST", "-Wall", "-Wextra", "-Werror" })
        else
            &paths.unit_test_c_flags;
        for (spec.extra_c_sources) |src| {
            mod.addCSourceFile(.{ .file = b.path(src), .flags = c_flags });
        }

        if (spec.wrap_symbols.len > 0 or (spec.is_posix_raw and ctx.target.result.os.tag == .linux)) {
            const test_obj = b.addObject(.{ .name = b.fmt("{s}_obj", .{spec.name}), .root_module = mod });
            const link_cmd = b.addSystemCommand(&.{ b.graph.zig_exe, "cc" });
            if (ctx.target.result.os.tag == .linux) {
                link_cmd.addArgs(&.{ "-no-pie", "-Wl,--image-base=0x70000000" });
            }
            for (spec.wrap_symbols) |sym| link_cmd.addArg(b.fmt("-Wl,--wrap={s}", .{sym}));
            if (spec.is_posix_raw and ctx.target.result.os.tag == .linux) {
                link_cmd.addArg("-Wl,--wrap=close");
            }
            link_cmd.addArg("-o");
            const out_bin = link_cmd.addOutputFileArg(spec.name);
            link_cmd.addArtifactArg(test_obj);
            link_cmd.addArtifactArg(ctx.bundle.fake_mmap_obj);
            if (ctx.target.result.os.tag == .linux) link_cmd.addArg("-Wl,--start-group");
            link_cmd.addArtifactArg(ctx.bundle.lib);
            link_cmd.addArtifactArg(if (spec.is_posix_raw) ctx.bundle.zig_archives.ra8_posix_test else ctx.bundle.zig_archives.ra8_posix);
            link_cmd.addArtifactArg(ctx.bundle.mocks_lib);
            if (spec.needs_ra8p1_prefixed) link_cmd.addArtifactArg(ctx.bundle.zig_archives.board_ra8p1_prefixed);
            for (ctx.bundle.zig_archives.standard) |archive| link_cmd.addArtifactArg(archive);
            if (ctx.target.result.os.tag == .linux) link_cmd.addArg("-Wl,--end-group");
            link_cmd.addArg("-lm");
            ctx.build_step.dependOn(&link_cmd.step);
            const run_cmd = std.Build.Step.Run.create(b, b.fmt("run {s}", .{spec.name}));
            run_cmd.addFileArg(out_bin);
            ctx.run_step.dependOn(&run_cmd.step);
        } else {
            const exe = b.addTest(.{
                .name = spec.name,
                .root_module = mod,
                .use_llvm = true,
                .use_lld = true,
            });
            if (std.mem.eql(u8, spec.name, "test_fw_if_fs")) {
                exe.root_module.linkLibrary(ctx.bundle.support_fw_if_fs);
                exe.root_module.linkLibrary(ctx.bundle.zig_archives.ra8_posix);
            } else if (std.mem.eql(u8, spec.name, "test_fw_os")) {
                exe.root_module.linkLibrary(ctx.bundle.support_fw_os);
            }
            ctx.bundle.attach(exe, ctx.target);
            if (std.mem.eql(u8, spec.name, "test_ra8_board_ek_ra8d2_camera_seam")) {
                exe.forceUndefinedSymbol("ra8_io_i2c_bus_bind_riic");
                exe.forceUndefinedSymbol("ra8_io_i2c_bus_as_ops");
            } else if (std.mem.eql(u8, spec.name, "test_ra8_board_ek_ra8d2_touch")) {
                exe.forceUndefinedSymbol("ra8_io_i2c_bus_bind_i3c_compat");
                exe.forceUndefinedSymbol("ra8_io_i2c_bus_as_ops");
            }
            if (spec.needs_ra8p1_prefixed) exe.root_module.linkLibrary(ctx.bundle.zig_archives.board_ra8p1_prefixed);
            ctx.build_step.dependOn(&exe.step);
            ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        }

        special.recordTest(b, ctx.manifest, "misc", spec.name);
        count += 1;
    }
    return count;
}

pub fn wireMiscPart1A(b: *std.Build, ctx: special.SpecialContext) usize {
    return wireMiscSpecs(b, ctx, &specs_a, "misc_p1a");
}
