// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig `hal` test suites ported from C (`RA8FW-1568`, part 1).

const std = @import("std");
const Translator = @import("translate_c").Translator;
const paths = @import("paths.zig");
const special = @import("special_tests.zig");

pub const SuiteSpec = struct {
    name: []const u8,
    root_source: []const u8,
    headers: []const u8,
    extra_include_dirs: []const []const u8 = &.{},
    wrap_symbols: []const []const u8 = &.{},
};

const cgc_usb_cov_common =
    "\n" ++
    \\ra8_err_t internal_mock_wait_oscsf_clear(uint8_t bit);
    \\ra8_err_t internal_mock_wait_oscsf_set(uint8_t bit);
    \\#define priv_ra8_cgc_wait_oscsf_clear internal_mock_wait_oscsf_clear
    \\#define priv_ra8_cgc_wait_oscsf_set internal_mock_wait_oscsf_set
    \\
    ;

const specs = [_]SuiteSpec{
    .{
        .name = "test_ra8_adc",
        .root_source = "hal/tests/ra8_adc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_adc.h"
        \\#include "ra8_adc_b_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_adc_scan",
        .root_source = "hal/tests/ra8_adc_scan_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_adc.h"
        \\#include "ra8_adc_b_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_adc_selfdiag",
        .root_source = "hal/tests/ra8_adc_selfdiag_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_adc.h"
        \\#include "ra8_adc_b_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_tsn.h"
        \\#include "ra8_tsn_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_canfd",
        .root_source = "hal/tests/ra8_canfd_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <string.h>
        \\#include "ra8_canfd.h"
        \\#include "ra8_canfd_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_system_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_canfd_afl",
        .root_source = "hal/tests/ra8_canfd_afl_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_canfd.h"
        \\#include "ra8_canfd_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_canfd_ctrl",
        .root_source = "hal/tests/ra8_canfd_ctrl_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_canfd.h"
        \\#include "ra8_canfd_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_system_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_canfd_frame_cov",
        .root_source = "hal/tests/ra8_canfd_frame_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_canfd.h"
        \\#include "ra8_canfd_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_canfd_tdc",
        .root_source = "hal/tests/ra8_canfd_tdc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_canfd.h"
        \\#include "ra8_canfd_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_cgc",
        .root_source = "hal/tests/ra8_cgc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_cgc.h"
        \\#include "ra8_cgc_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mrms_regs.h"
        \\#include "ra8_sram_regs.h"
        \\#include "ra8_system_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_cgc_eswclk_cov",
        .root_source = "hal/tests/ra8_cgc_eswclk_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_cgc.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_system_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_cgc_extended",
        .root_source = "hal/tests/ra8_cgc_extended_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_cgc.h"
        \\#include "ra8_cgc_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_system_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_cgc_usb_cov",
        .root_source = "hal/tests/ra8_cgc_usb_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_cgc.h"
        \\#include "ra8_cgc_internal.h"
        \\#include "ra8_cgc_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_system_regs.h"
        ++ cgc_usb_cov_common ++
            \\ra8_err_t ra8_cgc_pll2_enable_cov(uint8_t mul_int, uint8_t mul_quarters, ra8_plodiv_t div);
            \\ra8_err_t ra8_cgc_usbfs_clock_enable_cov(void);
            \\ra8_err_t ra8_cgc_usbhs_pll_enable_cov(void);
            \\ra8_err_t ra8_cgc_ensure_hoco_running_for_usb_ck_cov(void);
            \\#define ra8_cgc_pll2_enable ra8_cgc_pll2_enable_cov
            \\#define ra8_cgc_usbfs_clock_enable ra8_cgc_usbfs_clock_enable_cov
            \\#define ra8_cgc_usbhs_pll_enable ra8_cgc_usbhs_pll_enable_cov
            \\#define priv_ra8_cgc_ensure_hoco_running_for_usb_ck ra8_cgc_ensure_hoco_running_for_usb_ck_cov
            \\#undef RA8_OFF_TARGET
            \\#include "ra8_cgc_usb.c"
            \\
        ,
    },
    .{
        .name = "test_ra8_cgc_usb_cov2",
        .root_source = "hal/tests/ra8_cgc_usb_cov2_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_cgc.h"
        \\#include "ra8_cgc_internal.h"
        \\#include "ra8_cgc_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_system_regs.h"
        ++ cgc_usb_cov_common ++
            \\volatile uint8_t *internal_mock_ra8_sys_usbckcr(void);
            \\volatile uint8_t *internal_mock_ra8_sys_usb60ckcr(void);
            \\ra8_err_t ra8_cgc_pll2_enable_cov2(uint8_t mul_int, uint8_t mul_quarters, ra8_plodiv_t div);
            \\ra8_err_t ra8_cgc_usbfs_clock_enable_cov2(void);
            \\ra8_err_t ra8_cgc_usbhs_pll_enable_cov2(void);
            \\ra8_err_t ra8_cgc_ensure_hoco_running_for_usb_ck_cov2(void);
            \\#define ra8_sys_usbckcr internal_mock_ra8_sys_usbckcr
            \\#define ra8_sys_usb60ckcr internal_mock_ra8_sys_usb60ckcr
            \\#define ra8_cgc_pll2_enable ra8_cgc_pll2_enable_cov2
            \\#define ra8_cgc_usbfs_clock_enable ra8_cgc_usbfs_clock_enable_cov2
            \\#define ra8_cgc_usbhs_pll_enable ra8_cgc_usbhs_pll_enable_cov2
            \\#define priv_ra8_cgc_ensure_hoco_running_for_usb_ck ra8_cgc_ensure_hoco_running_for_usb_ck_cov2
            \\#undef RA8_OFF_TARGET
            \\#include "ra8_cgc_usb.c"
            \\
        ,
    },
    .{
        .name = "test_ra8_dac_b",
        .root_source = "hal/tests/ra8_dac_b_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_dac_b.h"
        \\#include "ra8_dac_b_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_dma",
        .root_source = "hal/tests/ra8_dma_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_dma.h"
        \\#include "ra8_dmac.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_dma.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_dma_cov",
        .root_source = "hal/tests/ra8_dma_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_dma.h"
        \\#include "ra8_dmac.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_mstp_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_dmac",
        .root_source = "hal/tests/ra8_dmac_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_dmac.h"
        \\#include "ra8_dmac_internal.h"
        \\#include "ra8_dmac_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_ether_phy",
        .root_source = "hal/tests/ra8_ether_phy_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_ether_phy.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_ether_phy_cov",
        .root_source = "hal/tests/ra8_ether_phy_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_ether_phy.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_fuelgauge",
        .root_source = "hal/tests/ra8_fuelgauge_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fuelgauge.h"
        \\#include "ra8_fuelgauge_max17048_regs.h"
        \\#include "ra8_i2c_bus_ops.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_glcdc",
        .root_source = "hal/tests/ra8_glcdc_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_board_memmap.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_glcdc.h"
        \\#include "ra8_glcdc_regs.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_glcdc_gamma",
        .root_source = "hal/tests/ra8_glcdc_gamma_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_glcdc.h"
        \\#include "ra8_glcdc_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_gpio",
        .root_source = "hal/tests/ra8_gpio_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_gpio_constants.h"
        \\#include "ra8_gpio_test_contracts.h"
        \\#include "ra8_icu.h"
        \\#include "ra8_icu_regs.h"
        \\#include "ra8_isr.h"
        \\#include "ra8_pfs_regs.h"
        \\#include "ra8_pin_interface.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\#include "ra8_port_regs.h"
        \\#include "ra8_port_utils.h"
        \\extern const ra8_pin_interface_t g_ra8_gpio_pin_interface;
        \\
        ,
    },
    .{
        .name = "test_ra8_gpt",
        .root_source = "hal/tests/ra8_gpt_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_dma.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_dma.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_gpt.h"
        \\#include "ra8_gpt_regs.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_gpt_capture",
        .root_source = "hal/tests/ra8_gpt_capture_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_gpt.h"
        \\#include "ra8_gpt_capture.h"
        \\#include "ra8_gpt_regs.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_gpt_pwm_dma",
        .root_source = "hal/tests/ra8_gpt_pwm_dma_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_dma.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_dma.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_gpt.h"
        \\#include "ra8_gpt_regs.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_mstp_regs.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_hw_err",
        .root_source = "hal/tests/ra8_hw_err_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_hw_err.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_hw_err_cov",
        .root_source = "hal/tests/ra8_hw_err_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_hw_err.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_i2c",
        .root_source = "hal/tests/ra8_i2c_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_i2c.h"
        \\#include "ra8_i2c_internal.h"
        \\#include "ra8_i2c_regs.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_i3c",
        .root_source = "hal/tests/ra8_i3c_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_i3c.h"
        \\#include "ra8_i3c_internal.h"
        \\#include "ra8_i3c_regs.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_i3c_cov",
        .root_source = "hal/tests/ra8_i3c_cov_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_i3c.h"
        \\#include "ra8_i3c_internal.h"
        \\#include "ra8_i3c_regs.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_ra8_i3c_i2c",
        .root_source = "hal/tests/ra8_i3c_i2c_test.zig",
        .headers =
        \\#include <stdbool.h>
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_i3c_i2c.h"
        \\#include "ra8_i3c_i2c_internal.h"
        \\#include "ra8_i3c_i2c_regs.h"
        \\#include "ra8_mstp.h"
        \\#include "test_ra8_i3c_i2c_fixture.h"
        \\
        ,
        .extra_include_dirs = &.{"hal/inc"},
    },
};

fn translateHeaders(
    b: *std.Build,
    ctx: special.SpecialContext,
    translate_c_dep: *std.Build.Dependency,
    spec: SuiteSpec,
    prefix: []const u8,
    idx: usize,
) *std.Build.Module {
    const wf = b.addWriteFiles();
    const hdr_file = wf.add(b.fmt("{s}_{d}_c_api.h", .{ prefix, idx }), spec.headers);
    const translator: Translator = .init(translate_c_dep, .{
        .c_source_file = hdr_file,
        .target = ctx.target,
        .optimize = ctx.c_optimize,
        .link_libc = false,
        .default_init = true,
    });
    translator.defineCMacro("RA8_OFF_TARGET", "1");
    translator.defineCMacro("UNIT_TEST", "1");
    translator.defineCMacro("static_assert", "_Static_assert");
    translator.defineCMacro("alignas", "_Alignas");
    translator.defineCMacro("alignof", "_Alignof");
    translator.defineCMacro("nullptr", "((void*)0)");
    for (spec.extra_include_dirs) |dir| translator.addIncludePath(b.path(dir));
    for (paths.test_shared_include_dirs) |dir| translator.addIncludePath(b.path(dir));
    for (paths.common_include_dirs) |dir| translator.addIncludePath(b.path(dir));
    return translator.mod;
}

pub fn wireSpecList(
    b: *std.Build,
    ctx: special.SpecialContext,
    list: []const SuiteSpec,
    prefix: []const u8,
) usize {
    var wanted_any = false;
    for (list) |spec| {
        if (special.matchesAnySuite(ctx.suite, ctx.filter, spec.name, &.{"hal"})) {
            wanted_any = true;
            break;
        }
    }
    if (!wanted_any) return 0;

    const translate_c_dep = b.dependency("translate_c", .{});
    var count: usize = 0;

    for (list, 0..) |spec, idx| {
        if (!special.matchesAnySuite(ctx.suite, ctx.filter, spec.name, &.{"hal"})) continue;

        const test_mod = b.createModule(.{
            .root_source_file = b.path(spec.root_source),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        test_mod.addImport("c", translateHeaders(b, ctx, translate_c_dep, spec, prefix, idx));

        const exe = b.addTest(.{
            .name = spec.name,
            .root_module = test_mod,
            .use_llvm = true,
            .use_lld = true,
        });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special.recordTest(b, ctx.manifest, "hal", spec.name);
        count += 1;
    }
    return count;
}

pub fn wireHalSuites(b: *std.Build, ctx: special.SpecialContext) usize {
    return wireSpecList(b, ctx, &specs, "hal1");
}
