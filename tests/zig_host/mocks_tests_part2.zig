// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Second half of the mock/app integration test specs.

const mocks_tests = @import("mocks_tests.zig");

pub const specs = [_]mocks_tests.MockTestSpec{
    .{
        .name = "test_app_lpm_deep_standby_3_demo",
        .root_source = "mocks/tests/app_lpm_deep_standby_3_demo_test.zig",
    },
    .{
        .name = "test_app_lpm_idle_demo",
        .root_source = "mocks/tests/app_lpm_idle_demo_test.zig",
    },
    .{
        .name = "test_app_lpm_software_standby_demo",
        .root_source = "mocks/tests/app_lpm_software_standby_demo_test.zig",
    },
    .{
        .name = "test_app_lpm_wake_matrix_demo",
        .root_source = "mocks/tests/app_lpm_wake_matrix_demo_test.zig",
    },
    .{
        .name = "test_app_lvd_monitor_demo",
        .root_source = "mocks/tests/app_lvd_monitor_demo_test.zig",
    },
    .{
        .name = "test_app_mem_subsystem",
        .root_source = "mocks/tests/app_mem_subsystem_test.zig",
    },
    .{
        .name = "test_app_modem_at_demo",
        .root_source = "mocks/tests/app_modem_at_demo_test.zig",
    },
    .{
        .name = "test_app_mpu_boot_map_hal",
        .root_source = "mocks/tests/app_mpu_boot_map_hal_test.zig",
    },
    .{
        .name = "test_app_mpu_partition_simple",
        .root_source = "mocks/tests/app_mpu_partition_simple_test.zig",
    },
    .{
        .name = "test_app_ota_ab_orchestration",
        .root_source = "mocks/tests/app_ota_ab_orchestration_test.zig",
    },
    .{
        .name = "test_app_pdg_delay_demo",
        .root_source = "mocks/tests/app_pdg_delay_demo_test.zig",
    },
    .{
        .name = "test_app_poeg_safe_shutoff",
        .root_source = "mocks/tests/app_poeg_safe_shutoff_test.zig",
    },
    .{
        .name = "test_app_power_profiler",
        .root_source = "mocks/tests/app_power_profiler_test.zig",
    },
    .{
        .name = "test_app_ra8_io_swap_demo",
        .root_source = "mocks/tests/app_ra8_io_swap_demo_test.zig",
    },
    .{
        .name = "test_app_ra8_sdhi_card_demo",
        .root_source = "mocks/tests/app_ra8_sdhi_card_demo_test.zig",
    },
    .{
        .name = "test_app_rng_demo",
        .root_source = "mocks/tests/app_rng_demo_test.zig",
    },
    .{
        .name = "test_app_rtc_alarm",
        .root_source = "mocks/tests/app_rtc_alarm_test.zig",
    },
    .{
        .name = "test_app_rtt_log_demo",
        .root_source = "mocks/tests/app_rtt_log_demo_test.zig",
    },
    .{
        .name = "test_app_scb_diag_demo",
        .root_source = "mocks/tests/app_scb_diag_demo_test.zig",
    },
    .{
        .name = "test_app_sdram_benchmark",
        .root_source = "mocks/tests/app_sdram_benchmark_test.zig",
    },
    .{
        .name = "test_app_spi_loopback",
        .root_source = "mocks/tests/app_spi_loopback_test.zig",
    },
    .{
        .name = "test_app_ssie_audio_loop",
        .root_source = "mocks/tests/app_ssie_audio_loop_test.zig",
    },
    .{
        .name = "test_app_threadx_blink",
        .root_source = "mocks/tests/app_threadx_blink_test.zig",
    },
    .{
        .name = "test_app_threadx_canfd_demo",
        .root_source = "mocks/tests/app_threadx_canfd_demo_test.zig",
    },
    .{
        .name = "test_app_threadx_fs_demo",
        .root_source = "mocks/tests/app_threadx_fs_demo_test.zig",
    },
    .{
        .name = "test_app_threadx_fs_levelx_demo",
        .root_source = "mocks/tests/app_threadx_fs_levelx_demo_test.zig",
    },
    .{
        .name = "test_app_threadx_ipc_demo",
        .root_source = "mocks/tests/app_threadx_ipc_demo_test.zig",
    },
    .{
        .name = "test_app_threadx_levelx_demo",
        .root_source = "mocks/tests/app_threadx_levelx_demo_test.zig",
    },
    .{
        .name = "test_app_threadx_mpu_partition_demo",
        .root_source = "mocks/tests/app_threadx_mpu_partition_demo_test.zig",
    },
    .{
        .name = "test_app_threadx_netx_tcp_echo",
        .root_source = "mocks/tests/app_threadx_netx_tcp_echo_test.zig",
    },
    .{
        .name = "test_app_threadx_usbx_cdc_demo",
        .root_source = "mocks/tests/app_threadx_usbx_cdc_demo_test.zig",
    },
    .{
        .name = "test_app_timer_capture_demo",
        .root_source = "mocks/tests/app_timer_capture_demo_test.zig",
    },
    .{
        .name = "test_app_touch_cal",
        .root_source = "mocks/tests/app_touch_cal_test.zig",
    },
    .{
        .name = "test_app_translate_eval_e2e",
        .root_source = "mocks/tests/app_translate_eval_e2e_test.zig",
        .zig_imports = &.{.{
            .name = "translate_e2e",
            .root_source = "../examples/ek_ra8d2/hw_validated/hil/translate_eval_e2e/src/translate_e2e_api.zig",
        }},
    },
    .{
        .name = "test_app_tz_nsc_cgc_usb",
        .root_source = "mocks/tests/app_tz_nsc_cgc_usb_test.zig",
    },
    .{
        .name = "test_app_tz_secure_only_usb_fs",
        .root_source = "mocks/tests/app_tz_secure_only_usb_fs_test.zig",
    },
    .{
        .name = "test_app_uart_hello",
        .root_source = "mocks/tests/app_uart_hello_test.zig",
    },
    .{
        .name = "test_app_ulpt_demo",
        .root_source = "mocks/tests/app_ulpt_demo_test.zig",
    },
    .{
        .name = "test_app_usb_cdc_echo",
        .root_source = "mocks/tests/app_usb_cdc_echo_test.zig",
        .zig_imports = &.{.{
            .name = "usb_cdc_echo_ch9",
            .root_source = "../examples/ek_ra8d2/hw_validated/manual/usb_cdc_echo/src/ch9.zig",
        }},
    },
    .{
        .name = "test_app_usb_hid_device",
        .root_source = "mocks/tests/app_usb_hid_device_test.zig",
    },
    .{
        .name = "test_app_usb_host_keyboard",
        .root_source = "mocks/tests/app_usb_host_keyboard_test.zig",
    },
    .{
        .name = "test_app_usb_host_msc_browse",
        .root_source = "mocks/tests/app_usb_host_msc_browse_test.zig",
    },
    .{
        .name = "test_app_usb_msc_device",
        .root_source = "mocks/tests/app_usb_msc_device_test.zig",
    },
    .{
        .name = "test_app_usb_printer_vendor",
        .root_source = "mocks/tests/app_usb_printer_vendor_test.zig",
        .zig_imports = &.{.{
            .name = "usb_printer_vendor_ch9",
            .root_source = "../examples/ek_ra8d2/hw_pending/manual/usb_printer_vendor/src/ch9.zig",
        }},
    },
    .{
        .name = "test_app_watchdog_demo",
        .root_source = "mocks/tests/app_watchdog_demo_test.zig",
    },
    .{
        .name = "test_app_wifi_hal_join",
        .root_source = "mocks/tests/app_wifi_hal_join_test.zig",
        .zig_imports = &.{.{
            .name = "wifi_hal_core",
            .root_source = "../examples/ek_ra8d2/hw_validated/c6/wifi_hal_join/src/wifi_hal_core.zig",
        }},
        .suites = &.{ "mocks", "wireless", "wifi" },
    },
    .{
        .name = "test_ra8_app_launcher_render",
        .root_source = "mocks/tests/ra8_app_launcher_render_test.zig",
    },
};
