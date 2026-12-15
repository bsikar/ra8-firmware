// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Native Zig mock/app-integration test suites ported from `tests/mocks/src/test_*.c`.

const std = @import("std");
const Translator = @import("translate_c").Translator;
const paths = @import("paths.zig");
const mocks_tests_part2 = @import("mocks_tests_part2.zig");
const special_tests = @import("special_tests.zig");

pub const ZigImportSpec = struct {
    name: []const u8,
    root_source: []const u8,
    import_c: bool = false,
};

pub const MockTestSpec = struct {
    name: []const u8,
    root_source: []const u8,
    headers: []const u8,
    extra_include_dirs: []const []const u8 = &.{},
    extra_c_sources: []const []const u8 = &.{},
    zig_imports: []const ZigImportSpec = &.{},
    suites: []const []const u8 = &.{"mocks"},
};

const specs_part1 = [_]MockTestSpec{
    .{
        .name = "test_app_acmphs_compare",
        .root_source = "mocks/tests/app_acmphs_compare_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_acmphs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_port_constants.h"
        \\
        ,
    },
    .{
        .name = "test_app_adc_b_demo",
        .root_source = "mocks/tests/app_adc_b_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_adc.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_app_agt_periodic",
        .root_source = "mocks/tests/app_agt_periodic_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_app_bkup_survival_demo",
        .root_source = "mocks/tests/app_bkup_survival_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\
        ,
    },
    .{
        .name = "test_app_blink_hal",
        .root_source = "mocks/tests/app_blink_hal_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_time.h"
        \\
        ,
    },
    .{
        .name = "test_app_blink_m33_hal",
        .root_source = "mocks/tests/app_blink_m33_hal_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_pcntr.h"
        \\#include "ra8_port_constants.h"
        \\#include "ra8_port_regs.h"
        \\
        ,
        .zig_imports = &.{.{
            .name = "blink_m33_hal",
            .root_source = "../examples/ek_ra8d2/hw_pending/blink_m33_hal/src/blink_m33_hal_step.zig",
            .import_c = true,
        }},
    },
    .{
        .name = "test_app_cac_accuracy_demo",
        .root_source = "mocks/tests/app_cac_accuracy_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\
        ,
    },
    .{
        .name = "test_app_cache_hal_enable_demo",
        .root_source = "mocks/tests/app_cache_hal_enable_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_app_can_classic_loopback",
        .root_source = "mocks/tests/app_can_classic_loopback_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_canfd.h"
        \\#include "ra8_canfd_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_app_canfd_filter_demo",
        .root_source = "mocks/tests/app_canfd_filter_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_canfd.h"
        \\#include "ra8_canfd_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_app_canfd_loopback",
        .root_source = "mocks/tests/app_canfd_loopback_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_canfd.h"
        \\#include "ra8_canfd_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_app_clock_check",
        .root_source = "mocks/tests/app_clock_check_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_cgc.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_system_regs.h"
        \\#include "ra8_time.h"
        \\
        ,
    },
    .{
        .name = "test_app_cpu1_pingpong",
        .root_source = "mocks/tests/app_cpu1_pingpong_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_dual_core.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_ipc.h"
        \\#include "ra8_ipc_regs.h"
        \\
        ,
    },
    .{
        .name = "test_app_crc_demo",
        .root_source = "mocks/tests/app_crc_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_crc.h"
        \\#include "ra8_crc_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_app_crypto_aes_demo",
        .root_source = "mocks/tests/app_crypto_aes_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_psa_crypto.h"
        \\
        ,
    },
    .{
        .name = "test_app_dac_b_demo",
        .root_source = "mocks/tests/app_dac_b_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_dac_b.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_app_dac_waveform",
        .root_source = "mocks/tests/app_dac_waveform_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_dac_b.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_app_display_pal_animation",
        .root_source = "mocks/tests/app_display_pal_animation_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_display_pal.h"
        \\#include "ra8_display_pal_lcd.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_panel_timing.h"
        \\
        ,
    },
    .{
        .name = "test_app_dma_memcopy_demo",
        .root_source = "mocks/tests/app_dma_memcopy_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_dmac.h"
        \\#include "ra8_dmac_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_app_dma_memcopy_hal",
        .root_source = "mocks/tests/app_dma_memcopy_hal_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_dmac.h"
        \\#include "ra8_dmac_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_app_doc_demo",
        .root_source = "mocks/tests/app_doc_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_doc_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_app_dotf_selftest_demo",
        .root_source = "mocks/tests/app_dotf_selftest_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\
        ,
    },
    .{
        .name = "test_app_drw_fill_demo",
        .root_source = "mocks/tests/app_drw_fill_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\
        ,
    },
    .{
        .name = "test_app_dtc_isr_arm_demo",
        .root_source = "mocks/tests/app_dtc_isr_arm_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_dtc_regs.h"
        \\#include "ra8_elc_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_icu_regs.h"
        \\#include "ra8_isr.h"
        \\
        ,
    },
    .{
        .name = "test_app_dtc_transfer_demo",
        .root_source = "mocks/tests/app_dtc_transfer_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_dtc_regs.h"
        \\#include "ra8_icu_regs.h"
        \\
        ,
    },
    .{
        .name = "test_app_ecc_monitor_demo",
        .root_source = "mocks/tests/app_ecc_monitor_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\
        ,
    },
    .{
        .name = "test_app_elc_event_demo",
        .root_source = "mocks/tests/app_elc_event_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_elc_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_app_epaper_refresh",
        .root_source = "mocks/tests/app_epaper_refresh_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\
        ,
    },
    .{
        .name = "test_app_eth_hal_bringup",
        .root_source = "mocks/tests/app_eth_hal_bringup_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_cgc.h"
        \\#include "ra8_err.h"
        \\#include "ra8_eth.h"
        \\#include "ra8_ether_regs.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_mstp_regs.h"
        \\
        ,
    },
    .{
        .name = "test_app_eth_loopback",
        .root_source = "mocks/tests/app_eth_loopback_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_etha_regs.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_app_flash_journal",
        .root_source = "mocks/tests/app_flash_journal_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_fake_xspi_flash.h"
        \\#include "ra8_xspi.h"
        \\
        ,
    },
    .{
        .name = "test_app_gpio_input_demo",
        .root_source = "mocks/tests/app_gpio_input_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\
        ,
    },
    .{
        .name = "test_app_gpt_capture_input",
        .root_source = "mocks/tests/app_gpt_capture_input_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_gpt.h"
        \\
        ,
    },
    .{
        .name = "test_app_gpt_edge_capture_count",
        .root_source = "mocks/tests/app_gpt_edge_capture_count_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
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
        .name = "test_app_gpt_pwm_demo",
        .root_source = "mocks/tests/app_gpt_pwm_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_gpt.h"
        \\
        ,
    },
    .{
        .name = "test_app_hal_timebase_demo",
        .root_source = "mocks/tests/app_hal_timebase_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_systick.h"
        \\
        ,
    },
    .{
        .name = "test_app_i2c_i3c_combined",
        .root_source = "mocks/tests/app_i2c_i3c_combined_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_i2c.h"
        \\#include "ra8_i3c.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_app_i2c_loopback",
        .root_source = "mocks/tests/app_i2c_loopback_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_i2c.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_app_i3c_i2c_peripheral_demo",
        .root_source = "mocks/tests/app_i3c_i2c_peripheral_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_i3c.h"
        \\
        ,
    },
    .{
        .name = "test_app_i3c_loopback",
        .root_source = "mocks/tests/app_i3c_loopback_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_gpio_constants.h"
        \\#include "ra8_i3c.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_port_utils.h"
        \\
        ,
    },
    .{
        .name = "test_app_icu_extint_demo",
        .root_source = "mocks/tests/app_icu_extint_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_icu.h"
        \\
        ,
    },
    .{
        .name = "test_app_iic_b_facade_demo",
        .root_source = "mocks/tests/app_iic_b_facade_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_i3c.h"
        \\#include "ra8_i3c_i2c_regs.h"
        \\#include "ra8_io_i2c_bus.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_app_iwdt_demo",
        .root_source = "mocks/tests/app_iwdt_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_iwdt.h"
        \\
        ,
    },
    .{
        .name = "test_app_kint_demo",
        .root_source = "mocks/tests/app_kint_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_icu.h"
        \\
        ,
    },
    .{
        .name = "test_app_lcd_demo",
        .root_source = "mocks/tests/app_lcd_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_board_memmap.h"
        \\#include "ra8_cgc.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_glcdc.h"
        \\#include "ra8_glcdc_regs.h"
        \\#include "ra8_system_regs.h"
        \\#include "ra8_time.h"
        \\
        ,
    },
    .{
        .name = "test_app_lpm_deep_sleep_demo",
        .root_source = "mocks/tests/app_lpm_deep_sleep_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_lpm.h"
        \\#include "ra8_lpm_regs.h"
        \\
        ,
    },
    .{
        .name = "test_app_lpm_deep_standby_1_demo",
        .root_source = "mocks/tests/app_lpm_deep_standby_1_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_lpm.h"
        \\#include "ra8_lpm_regs.h"
        \\
        ,
    },
    .{
        .name = "test_app_lpm_deep_standby_2_demo",
        .root_source = "mocks/tests/app_lpm_deep_standby_2_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_lpm.h"
        \\#include "ra8_lpm_regs.h"
        \\
        ,
    },
};

fn translateHeaders(
    b: *std.Build,
    ctx: special_tests.SpecialContext,
    translate_c_dep: *std.Build.Dependency,
    idx: usize,
    header_source: []const u8,
    extra_include_dirs: []const []const u8,
) *std.Build.Module {
    const wf = b.addWriteFiles();
    const hdr_file = wf.add(b.fmt("mocks_{d}_c_api.h", .{idx}), header_source);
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
    for (extra_include_dirs) |dir| {
        translator.addIncludePath(b.path(dir));
    }
    for (paths.test_shared_include_dirs) |dir| {
        translator.addIncludePath(b.path(dir));
    }
    paths.addTranslatorCommonIncludes(b, &translator);
    return translator.mod;
}

pub fn wireMocksSuites(b: *std.Build, ctx: special_tests.SpecialContext) usize {
    var wanted_any = false;
    const all_specs = specs_part1 ++ mocks_tests_part2.specs;
    for (all_specs) |spec| {
        if (special_tests.matchesAnySuite(ctx, spec.name, spec.suites)) {
            wanted_any = true;
            break;
        }
    }
    if (!wanted_any) return 0;

    const translate_c_dep = b.dependency("translate_c", .{});
    var header_cache = std.StringHashMap(*std.Build.Module).init(b.allocator);
    var count: usize = 0;

    for (all_specs, 0..) |spec, idx| {
        if (!special_tests.matchesAnySuite(ctx, spec.name, spec.suites)) {
            continue;
        }
        const c_mod = if (spec.extra_include_dirs.len == 0) blk: {
            const gop = header_cache.getOrPut(spec.headers) catch @panic("OOM");
            if (!gop.found_existing) {
                gop.value_ptr.* = translateHeaders(b, ctx, translate_c_dep, idx, spec.headers, &.{});
            }
            break :blk gop.value_ptr.*;
        } else translateHeaders(b, ctx, translate_c_dep, idx, spec.headers, spec.extra_include_dirs);

        const test_mod = b.createModule(.{
            .root_source_file = b.path(spec.root_source),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
            .link_libc = true,
            .sanitize_c = .off,
        });
        test_mod.addImport("c", c_mod);
        test_mod.addImport("ra8_io", ctx.bundle.zig_archives.ra8_io.root_module);
        const hal_ext_mod = b.createModule(.{
            .root_source_file = b.path("support/zig/ra8_hal_ext.zig"),
            .target = ctx.target,
            .optimize = ctx.c_optimize,
        });
        test_mod.addImport("ra8_hal_ext", hal_ext_mod);

        for (spec.zig_imports) |zi| {
            const zmod = b.createModule(.{
                .root_source_file = b.path(zi.root_source),
                .target = ctx.target,
                .optimize = ctx.c_optimize,
                .link_libc = true,
                .sanitize_c = .off,
            });
            if (zi.import_c) {
                zmod.addImport("c", c_mod);
            }
            test_mod.addImport(zi.name, zmod);
        }

        if (spec.extra_c_sources.len > 0) {
            for (spec.extra_include_dirs) |dir| {
                test_mod.addIncludePath(b.path(dir));
            }
            paths.addCommonIncludes(b, test_mod, ctx.bundle.c6proto);
            for (spec.extra_c_sources) |src| {
                if (std.mem.endsWith(u8, src, ".zig")) {
                    const zmod = b.createModule(.{
                        .root_source_file = b.path(src),
                        .target = ctx.target,
                        .optimize = ctx.c_optimize,
                        .link_libc = true,
                    });
                    const zobj = b.addObject(.{
                        .name = b.fmt("mocks_zig_{s}_{d}", .{ std.fs.path.stem(src), idx }),
                        .root_module = zmod,
                        .use_llvm = true,
                    });
                    test_mod.addObject(zobj);
                } else {
                    test_mod.addCSourceFile(.{
                        .file = b.path(src),
                        .flags = &paths.special_test_c_flags,
                    });
                }
            }
        }

        const exe = b.addTest(.{
            .name = spec.name,
            .root_module = test_mod,
            .use_llvm = true,
            .use_lld = true,
        });
        ctx.bundle.attach(exe, ctx.target);
        ctx.build_step.dependOn(&exe.step);
        ctx.run_step.dependOn(&b.addRunArtifact(exe).step);
        special_tests.recordTest(b, ctx.manifest, "mocks", spec.name);
        count += 1;
    }
    return count;
}
