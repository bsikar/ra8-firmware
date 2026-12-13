// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Second half of the mock/app integration test specs.

const mocks_tests = @import("mocks_tests.zig");

pub const specs = [_]mocks_tests.MockTestSpec{
    .{
        .name = "test_app_lpm_deep_standby_3_demo",
        .root_source = "mocks/tests/app_lpm_deep_standby_3_demo_test.zig",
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
        .name = "test_app_lpm_idle_demo",
        .root_source = "mocks/tests/app_lpm_idle_demo_test.zig",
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
        .name = "test_app_lpm_software_standby_demo",
        .root_source = "mocks/tests/app_lpm_software_standby_demo_test.zig",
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
        .name = "test_app_lpm_wake_matrix_demo",
        .root_source = "mocks/tests/app_lpm_wake_matrix_demo_test.zig",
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
        .name = "test_app_lvd_monitor_demo",
        .root_source = "mocks/tests/app_lvd_monitor_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_lvd_regs.h"
        \\#include "ra8_system_regs.h"
        \\
        ,
    },
    .{
        .name = "test_app_mem_subsystem",
        .root_source = "mocks/tests/app_mem_subsystem_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_arena.h"
        \\#include "ra8_err.h"
        \\#include "ra8_slab.h"
        \\#include "ra8_tile_cache.h"
        \\#include "ra8_vmem_stream.h"
        \\#include "ra8_vsource.h"
        \\
        ,
    },
    .{
        .name = "test_app_modem_at_demo",
        .root_source = "mocks/tests/app_modem_at_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_modem_at.h"
        \\
        ,
    },
    .{
        .name = "test_app_mpu_boot_map_hal",
        .root_source = "mocks/tests/app_mpu_boot_map_hal_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mpu.h"
        \\#include "ra8_mpu_regs.h"
        \\
        ,
    },
    .{
        .name = "test_app_mpu_partition_simple",
        .root_source = "mocks/tests/app_mpu_partition_simple_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mpu.h"
        \\#include "ra8_mpu_regs.h"
        \\
        ,
    },
    .{
        .name = "test_app_ota_ab_orchestration",
        .root_source = "mocks/tests/app_ota_ab_orchestration_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_ota.h"
        \\#include "ra8_rsip.h"
        \\
        ,
    },
    .{
        .name = "test_app_pdg_delay_demo",
        .root_source = "mocks/tests/app_pdg_delay_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\
        ,
    },
    .{
        .name = "test_app_poeg_safe_shutoff",
        .root_source = "mocks/tests/app_poeg_safe_shutoff_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_gpt.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_poeg.h"
        \\#include "ra8_poeg_regs.h"
        \\
        ,
    },
    .{
        .name = "test_app_power_profiler",
        .root_source = "mocks/tests/app_power_profiler_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_isr.h"
        \\#include "ra8_lpm.h"
        \\#include "ra8_lpm_regs.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_power_profile.h"
        \\
        ,
    },
    .{
        .name = "test_app_ra8_io_swap_demo",
        .root_source = "mocks/tests/app_ra8_io_swap_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_check.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_fake_xspi_flash.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_io_blockdev.h"
        \\#include "ra8_io_blockdev_ram.h"
        \\#include "ra8_io_blockdev_xspi.h"
        \\#include "ra8_io_stream.h"
        \\#include "ra8_io_stream_ram.h"
        \\#include "ra8_io_vfs.h"
        \\#include "ra8_xspi.h"
        \\
        ,
    },
    .{
        .name = "test_app_ra8_sdhi_card_demo",
        .root_source = "mocks/tests/app_ra8_sdhi_card_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\
        ,
    },
    .{
        .name = "test_app_rng_demo",
        .root_source = "mocks/tests/app_rng_demo_test.zig",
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
        .name = "test_app_rtc_alarm",
        .root_source = "mocks/tests/app_rtc_alarm_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_rtc.h"
        \\#include "ra8_rtc_regs.h"
        \\
        ,
    },
    .{
        .name = "test_app_rtt_log_demo",
        .root_source = "mocks/tests/app_rtt_log_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\
        ,
    },
    .{
        .name = "test_app_scb_diag_demo",
        .root_source = "mocks/tests/app_scb_diag_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_board_memmap.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_scb.h"
        \\#include "ra8_target_model.h"
        \\
        ,
    },
    .{
        .name = "test_app_sdram_benchmark",
        .root_source = "mocks/tests/app_sdram_benchmark_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_sdramc.h"
        \\
        ,
    },
    .{
        .name = "test_app_spi_loopback",
        .root_source = "mocks/tests/app_spi_loopback_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_spi.h"
        \\#include "ra8_spi_regs.h"
        \\
        ,
    },
    .{
        .name = "test_app_ssie_audio_loop",
        .root_source = "mocks/tests/app_ssie_audio_loop_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_ssie.h"
        \\#include "ra8_ssie_regs.h"
        \\
        ,
    },
    .{
        .name = "test_app_threadx_blink",
        .root_source = "mocks/tests/app_threadx_blink_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\
        ,
    },
    .{
        .name = "test_app_threadx_canfd_demo",
        .root_source = "mocks/tests/app_threadx_canfd_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_canfd.h"
        \\#include "ra8_cgc.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_system_regs.h"
        \\
        ,
    },
    .{
        .name = "test_app_threadx_fs_demo",
        .root_source = "mocks/tests/app_threadx_fs_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_cgc.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_system_regs.h"
        \\#include "ra8_time.h"
        \\
        ,
    },
    .{
        .name = "test_app_threadx_fs_levelx_demo",
        .root_source = "mocks/tests/app_threadx_fs_levelx_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_cgc.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fs.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_sci.h"
        \\#include "ra8_system_regs.h"
        \\#include "ra8_time.h"
        \\
        ,
    },
    .{
        .name = "test_app_threadx_ipc_demo",
        .root_source = "mocks/tests/app_threadx_ipc_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_ipc.h"
        \\#include "ra8_ipc_regs.h"
        \\#include "ra8_pin_validator.h"
        \\
        ,
    },
    .{
        .name = "test_app_threadx_levelx_demo",
        .root_source = "mocks/tests/app_threadx_levelx_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_cgc.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_fake_mmio.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_sci_regs.h"
        \\#include "ra8_system_regs.h"
        \\#include "ra8_time.h"
        \\
        ,
    },
    .{
        .name = "test_app_threadx_mpu_partition_demo",
        .root_source = "mocks/tests/app_threadx_mpu_partition_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_board_memmap.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_mpu.h"
        \\#include "ra8_mpu_regs.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_target_model.h"
        \\
        ,
    },
    .{
        .name = "test_app_threadx_netx_tcp_echo",
        .root_source = "mocks/tests/app_threadx_netx_tcp_echo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_cgc.h"
        \\#include "ra8_err.h"
        \\#include "ra8_eth.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_system_regs.h"
        \\
        ,
    },
    .{
        .name = "test_app_threadx_systick_retune",
        .root_source = "mocks/tests/app_threadx_systick_retune_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "fw_if_clock.h"
        \\#include "fw_if_clock_ra8.h"
        \\#include "ra8_cgc.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_system_regs.h"
        \\#include "ra8_threadx.h"
        \\
        ,
    },
    .{
        .name = "test_app_threadx_usbx_cdc_demo",
        .root_source = "mocks/tests/app_threadx_usbx_cdc_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_usb_pal.h"
        \\
        ,
    },
    .{
        .name = "test_app_timer_capture_demo",
        .root_source = "mocks/tests/app_timer_capture_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_gpt.h"
        \\#include "ra8_mstp.h"
        \\
        ,
    },
    .{
        .name = "test_app_touch_cal",
        .root_source = "mocks/tests/app_touch_cal_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_touch_cal.h"
        \\
        ,
    },
    .{
        .name = "test_app_translate_eval_e2e",
        .root_source = "mocks/tests/app_translate_eval_e2e_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "translate_e2e.h"
        \\
        ,
        .extra_include_dirs = &.{"../examples/ek_ra8d2/hw_pending/translate_eval_e2e/inc"},
        .extra_c_sources = &.{ "../examples/ek_ra8d2/hw_pending/translate_eval_e2e/src/translate_e2e_core.zig", "../examples/ek_ra8d2/hw_pending/translate_eval_e2e/src/translate_e2e_fixture.zig" },
    },
    .{
        .name = "test_app_tz_nsc_cgc_usb",
        .root_source = "mocks/tests/app_tz_nsc_cgc_usb_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_cgc.h"
        \\#include "ra8_cgc_regs.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_gpio_constants.h"
        \\#include "ra8_nsc_cgc.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\#include "ra8_port_utils.h"
        \\#include "ra8_usb_pal.h"
        \\
        ,
    },
    .{
        .name = "test_app_tz_secure_only_usb_fs",
        .root_source = "mocks/tests/app_tz_secure_only_usb_fs_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_gpio_constants.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\#include "ra8_port_utils.h"
        \\#include "ra8_usb_pal.h"
        \\
        ,
    },
    .{
        .name = "test_app_uart_hello",
        .root_source = "mocks/tests/app_uart_hello_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_gpio_constants.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\#include "ra8_port_utils.h"
        \\#include "ra8_sci.h"
        \\#include "ra8_sci_regs.h"
        \\
        ,
    },
    .{
        .name = "test_app_ulpt_demo",
        .root_source = "mocks/tests/app_ulpt_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_ulpt.h"
        \\
        ,
    },
    .{
        .name = "test_app_usb_cdc_echo",
        .root_source = "mocks/tests/app_usb_cdc_echo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_attributes.h"
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_gpio_constants.h"
        \\#include "ra8_mstp.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\#include "ra8_port_utils.h"
        \\#include "ra8_usb.h"
        \\#include "ra8_usb_cdc.h"
        \\#include "ra8_usb_regs.h"
        \\#include "usb_cdc_echo_ch9.h"
        \\
        ,
        .extra_include_dirs = &.{"../examples/ek_ra8d2/hw_validated/manual/usb_cdc_echo/inc"},
    },
    .{
        .name = "test_app_usb_hid_device",
        .root_source = "mocks/tests/app_usb_hid_device_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_usb_pal.h"
        \\
        ,
    },
    .{
        .name = "test_app_usb_host_keyboard",
        .root_source = "mocks/tests/app_usb_host_keyboard_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\#include "ra8_port_utils.h"
        \\#include "ra8_sci.h"
        \\#include "ra8_usb_hhid.h"
        \\
        ,
    },
    .{
        .name = "test_app_usb_host_msc_browse",
        .root_source = "mocks/tests/app_usb_host_msc_browse_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\#include "ra8_port_utils.h"
        \\#include "ra8_usb_hmsc.h"
        \\
        ,
    },
    .{
        .name = "test_app_usb_msc_device",
        .root_source = "mocks/tests/app_usb_msc_device_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_board_ek_ra8d2.h"
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_gpio_constants.h"
        \\#include "ra8_pin_validator.h"
        \\#include "ra8_port_constants.h"
        \\#include "ra8_port_utils.h"
        \\#include "ra8_usb_pal.h"
        \\
        ,
    },
    .{
        .name = "test_app_usb_printer_vendor",
        .root_source = "mocks/tests/app_usb_printer_vendor_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_usb.h"
        \\#include "usb_printer_vendor_ch9.h"
        \\
        ,
        .extra_include_dirs = &.{"../examples/ek_ra8d2/hw_pending/manual/usb_printer_vendor/inc"},
    },
    .{
        .name = "test_app_watchdog_demo",
        .root_source = "mocks/tests/app_watchdog_demo_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_fake_mmap.h"
        \\#include "ra8_iwdt.h"
        \\#include "ra8_reset.h"
        \\
        ,
    },
    .{
        .name = "test_app_wifi_hal_join",
        .root_source = "mocks/tests/app_wifi_hal_join_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_err.h"
        \\#include "ra8_wifi.h"
        \\#include "ra8_wifi_backend.h"
        \\#include "wifi_hal_join.h"
        \\
        ,
        .extra_include_dirs = &.{"../examples/ek_ra8d2/hw_validated/c6/wifi_hal_join/inc"},
        .extra_c_sources = &.{"../examples/ek_ra8d2/hw_validated/c6/wifi_hal_join/src/wifi_hal_core.zig"},
        .suites = &.{ "mocks", "wireless", "wifi" },
    },
    .{
        .name = "test_ra8_app_launcher_render",
        .root_source = "mocks/tests/ra8_app_launcher_render_test.zig",
        .headers =
        \\#include <stddef.h>
        \\#include <stdint.h>
        \\#include <stdbool.h>
        \\#include "ra8_app.h"
        \\#include "ra8_appimg.h"
        \\#include "ra8_box.h"
        \\#include "ra8_err.h"
        \\#include "ra8_gfx.h"
        \\#include "ra8_gfx_font.h"
        \\#include "ra8_ui.h"
        \\#include "ra8_widget.h"
        \\
        ,
    },
};
