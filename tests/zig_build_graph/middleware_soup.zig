//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Additional vendored middleware (`USES`) records for the root Zig build
//! graph, split out of middleware.zig to keep each file well below the
//! repository line-count ceiling.

const std = @import("std");
const middleware = @import("middleware.zig");
const Middleware = middleware.Middleware;

/// Mbed TLS 4.x + TF-PSA-Crypto 1.x over ThreadX and NetX Duo, matching
/// cmake/mbedtls.cmake and port/mbedtls/CMakeLists.txt.
pub const mbedtls = Middleware{
    .name = "mbedtls",
    .soup_c_dirs = &.{
        "pkg:mbedtls/library",
        "pkg:tf_psa_crypto/core",
        "pkg:tf_psa_crypto/drivers/builtin/src",
        "pkg:tf_psa_crypto/platform",
        "pkg:tf_psa_crypto/utilities",
        "pkg:tf_psa_crypto/extras",
    },
    .soup_asm_dirs = &.{},
    .replaced_basenames = &.{},
    .project_sources = &.{},
    .private_include_dirs = &.{},
    .public_include_dirs = &.{ "port/mbedtls/inc", "port/mbedtls" },
    .public_system_include_dirs = &.{
        "pkg:mbedtls/include",
        "pkg:tf_psa_crypto/include",
        "pkg:tf_psa_crypto/drivers/builtin/include",
        "pkg:tf_psa_crypto/core",
        "pkg:tf_psa_crypto/dispatch",
        "pkg:tf_psa_crypto/drivers/builtin/src",
        "pkg:tf_psa_crypto/platform",
        "pkg:tf_psa_crypto/utilities",
        "pkg:tf_psa_crypto/extras",
    },
    .private_system_include_dirs = &.{"pkg:mbedtls/library"},
    .public_defines = &.{
        "-DMBEDTLS_CONFIG_FILE=<mbedtls_config.h>",
        "-DTF_PSA_CRYPTO_CONFIG_FILE=<tf_psa_crypto_config.h>",
    },
    .link_options = &.{},
    .link_objects = true,
};

/// Espressif esp-hosted-mcu host driver + protobuf-c over ThreadX and the
/// RA8 SPI port, matching cmake/esp_hosted.cmake and port/esp-hosted/CMakeLists.txt.
pub const esp_hosted = Middleware{
    .name = "esp_hosted",
    .soup_c_dirs = &.{},
    .soup_asm_dirs = &.{},
    .replaced_basenames = &.{},
    .project_sources = &.{},
    .private_include_dirs = &.{
        "port/esp-hosted/src",
        "libs/ra8_io/inc",
        "libs/ra8_c6link/inc",
        "libs/ra8_hal/inc",
        "libs/if/inc",
        "soc/ra8/inc",
    },
    .public_include_dirs = &.{},
    .soup_c_sources = &.{
        "pkg:esp_hosted/common/proto/esp_hosted_rpc.pb-c.c",
        "pkg:protobuf_c/protobuf-c/protobuf-c.c",
        "pkg:esp_hosted/host/api/src/esp_hosted_transport_config.c",
        "pkg:esp_hosted/host/drivers/power_save/power_save_drv.c",
        "pkg:esp_hosted/host/drivers/serial/serial_ll_if.c",
        "pkg:esp_hosted/host/drivers/transport/spi/spi_drv.c",
        "pkg:esp_hosted/host/drivers/transport/transport_util.c",
        "pkg:esp_hosted/host/utils/stats.c",
    },
    .public_system_include_dirs = &.{
        "port/esp-hosted/inc",
        "port/esp-hosted/inc/idf_compat",
        "pkg:esp_hosted/host",
        "pkg:esp_hosted/host/api/include",
        "pkg:esp_hosted/host/api/priv",
        "pkg:esp_hosted/host/drivers/transport",
        "pkg:esp_hosted/host/drivers/transport/spi",
        "pkg:esp_hosted/host/drivers/transport/sdio",
        "pkg:esp_hosted/host/drivers/serial",
        "pkg:esp_hosted/host/drivers/virtual_serial_if",
        "pkg:esp_hosted/host/drivers/bt",
        "pkg:esp_hosted/host/drivers/power_save",
        "pkg:esp_hosted/host/drivers/rpc/core",
        "pkg:esp_hosted/host/drivers/rpc/slaveif",
        "pkg:esp_hosted/host/drivers/rpc/wrap",
        "pkg:esp_hosted/host/utils",
        "pkg:esp_hosted/common",
        "pkg:esp_hosted/common/log",
        "pkg:esp_hosted/common/mempool/include",
        "pkg:esp_hosted/common/proto",
        "pkg:protobuf_c",
        "pkg:esp_hosted/common/rpc",
        "pkg:esp_hosted/common/transport",
        "pkg:esp_hosted/common/utils",
        "arch/armv8m/inc",
        "libs/ra8_core/inc",
        "libs/ra8_check/inc",
        "libs/ra8_board_ek_ra8d2/inc",
    },
    .public_defines = &.{},
    .private_defines = &.{
        "-Dlikely=HOSTED_LIKELY",
        "-Dunlikely=HOSTED_UNLIKELY",
        "-Dcalloc=hosted_calloc",
    },
    .link_options = &.{},
    .requires = &.{"rtos_tx_compat"},
    .link_objects = true,
    .zig_sources = &.{
        .{
            .path = "port/esp-hosted/src/ra8_esp_hosted_pins.zig",
            .cpu = &@import("std").Target.arm.cpu.cortex_m85,
            .c_headers = &.{ "stdint.h", "ra8_board_ek_ra8d2_connectors.h", "ra8_port_constants.h", "ra8_esp_hosted_pins.h" },
        },
        .{
            .path = "port/esp-hosted/src/ra8_esp_hosted_fmt.zig",
            .cpu = &@import("std").Target.arm.cpu.cortex_m85,
            .c_headers = &.{ "stdint.h", "stddef.h", "stdarg.h", "ra8_attributes.h", "ra8_esp_hosted_fmt_internal.h" },
        },
        .{
            .path = "port/esp-hosted/src/ra8_esp_hosted_log.zig",
            .cpu = &@import("std").Target.arm.cpu.cortex_m85,
            .c_headers = &.{
                "stdint.h",  "stddef.h",                      "stdarg.h",                      "esp_log.h",             "ra8_attributes.h",
                "ra8_log.h", "ra8_esp_hosted_fmt_internal.h", "ra8_esp_hosted_log_internal.h", "ra8_esp_hosted_port.h", "ra8_esp_hosted_rtos_internal.h",
            },
        },
        .{
            .path = "port/esp-hosted/src/ra8_esp_hosted_osi_absent.zig",
            .cpu = &@import("std").Target.arm.cpu.cortex_m85,
            .c_headers = &.{
                "stdint.h",                      "stddef.h",                  "esp_hosted_os_abstraction.h",   "esp_log.h",
                "port_esp_hosted_host_config.h", "port_esp_hosted_host_os.h", "ra8_esp_hosted_osi_internal.h",
            },
        },
        .{
            .path = "port/esp-hosted/src/ra8_esp_hosted_spi.zig",
            .cpu = &@import("std").Target.arm.cpu.cortex_m85,
            .c_headers = &.{
                "stdint.h",                        "transport_drv.h",      "port_esp_hosted_host_os.h", "port_esp_hosted_host_spi.h",
                "ra8_board_ek_ra8d2_connectors.h", "ra8_err.h",            "ra8_esp_hosted_pins.h",     "ra8_esp_hosted_spi_internal.h",
                "ra8_gpio_constants.h",            "ra8_io_spi_bus.h",     "ra8_io_spi_bus_sci_spi.h",  "ra8_log.h",
                "ra8_pin_interface.h",             "ra8_port_constants.h", "ra8_port_utils.h",          "ra8_sci_spi.h",
                "ra8_spi.h",
            },
        },
        .{
            .path = "port/esp-hosted/src/ra8_esp_hosted_gpio_edge.zig",
            .cpu = &@import("std").Target.arm.cpu.cortex_m85,
            .c_headers = &.{
                "stdint.h",  "tx_api.h",            "ra8_err.h",            "ra8_esp_hosted_gpio_internal.h", "ra8_icu_regs.h",
                "ra8_log.h", "ra8_pin_interface.h", "ra8_port_constants.h",
            },
        },
        .{
            .path = "port/esp-hosted/src/ra8_esp_hosted_gpio.zig",
            .cpu = &@import("std").Target.arm.cpu.cortex_m85,
            .c_headers = &.{
                "stdint.h",    "esp_hosted_power_save.h",        "port_esp_hosted_host_config.h", "port_esp_hosted_host_os.h",
                "ra8_err.h",   "ra8_esp_hosted_gpio_internal.h", "ra8_esp_hosted_pins.h",         "ra8_icu_regs.h",
                "ra8_log.h",   "ra8_pin_interface.h",            "ra8_port_constants.h",          "ra8_port_utils.h",
                "ra8_reset.h",
            },
        },
        .{
            .path = "port/esp-hosted/src/ra8_esp_hosted_rtos_pool.zig",
            .cpu = &@import("std").Target.arm.cpu.cortex_m85,
            .c_headers = &.{
                "stdint.h",  "stddef.h",                  "tx_api.h", "ra8_err.h", "ra8_esp_hosted_port.h", "ra8_esp_hosted_rtos_internal.h",
                "ra8_log.h", "port_esp_hosted_host_os.h",
            },
        },
        .{
            .path = "port/esp-hosted/src/ra8_esp_hosted_rtos_sync.zig",
            .cpu = &@import("std").Target.arm.cpu.cortex_m85,
            .c_headers = &.{
                "stdint.h",  "stddef.h",                  "tx_api.h", "ra8_err.h", "ra8_esp_hosted_port.h", "ra8_esp_hosted_rtos_internal.h",
                "ra8_log.h", "port_esp_hosted_host_os.h",
            },
        },
        .{
            .path = "port/esp-hosted/src/ra8_esp_hosted_rtos.zig",
            .cpu = &@import("std").Target.arm.cpu.cortex_m85,
            .c_headers = &.{
                "stdint.h",  "stddef.h",              "tx_api.h",                       "fw_if_clock.h", "ra8_board_ek_ra8d2_clock_profile.h",
                "ra8_err.h", "ra8_esp_hosted_port.h", "ra8_esp_hosted_rtos_internal.h", "ra8_log.h",     "port_esp_hosted_host_os.h",
            },
        },
        .{
            .path = "port/esp-hosted/src/ra8_esp_hosted_osi.zig",
            .cpu = &@import("std").Target.arm.cpu.cortex_m85,
            .c_headers = &.{
                "stdint.h",                      "stddef.h",                      "stdarg.h",                  "esp_hosted_os_abstraction.h", "esp_hosted_transport_config.h",
                "esp_log.h",                     "port_esp_hosted_host_config.h", "port_esp_hosted_host_os.h", "port_esp_hosted_host_spi.h",  "ra8_esp_hosted_gpio_internal.h",
                "ra8_esp_hosted_log_internal.h", "ra8_esp_hosted_osi_internal.h", "ra8_esp_hosted_pins.h",     "ra8_esp_hosted_port.h",       "ra8_esp_hosted_rtos_internal.h",
                "ra8_esp_hosted_spi_internal.h", "ra8_log.h",
            },
        },
        .{
            .path = "port/esp-hosted/src/ra8_esp_hosted_port.zig",
            .cpu = &@import("std").Target.arm.cpu.cortex_m85,
            .c_headers = &.{
                "stdint.h",                       "ra8_esp_hosted_port.h",          "esp_hosted_os_abstraction.h",   "port_esp_hosted_host_config.h",
                "port_esp_hosted_host_os.h",      "ra8_esp_hosted_gpio_internal.h", "ra8_esp_hosted_osi_internal.h", "ra8_esp_hosted_pins.h",
                "ra8_esp_hosted_port_internal.h", "ra8_esp_hosted_rtos_internal.h", "ra8_esp_hosted_spi_internal.h", "ra8_port_constants.h",
                "ra8_log.h",                      "esp_log.h",
            },
        },
        .{
            .path = "port/esp-hosted/src/ra8_esp_hosted_c6link.zig",
            .cpu = &@import("std").Target.arm.cpu.cortex_m85,
            .c_headers = &.{
                "stdint.h",                  "ra8_esp_hosted_c6link.h",    "esp_hosted_os_abstraction.h", "port_esp_hosted_host_config.h",
                "port_esp_hosted_host_os.h", "port_esp_hosted_host_spi.h", "ra8_c6link.h",                "ra8_c6link_transport.h",
                "ra8_err.h",                 "ra8_esp_hosted_port.h",      "transport_drv.h",
            },
        },
    },
    .app_sources = &.{},
    .app_include_dirs = &.{
        "port/esp-hosted/inc",
        "port/esp-hosted/inc/idf_compat",
        "port/esp-hosted/src",
        "libs/ra8_io/inc",
        "libs/ra8_c6link/inc",
    },
    .zig_libraries = &.{"ra8_io"},
};

/// Apache NimBLE 1.10.0 host stack + ThreadX NPL port, matching
/// cmake/nimble.cmake and port/nimble/CMakeLists.txt.
pub const nimble = Middleware{
    .name = "nimble",
    .soup_c_dirs = &.{},
    .soup_asm_dirs = &.{},
    .replaced_basenames = &.{},
    .project_sources = &.{},
    .private_include_dirs = &.{ "libs/ra8_core/inc", "libs/ra8_hal/inc" },
    .public_include_dirs = &.{},
    .soup_c_globs = &.{.{
        .dir = "pkg:nimble/nimble/host/src",
        .excluded_prefixes = &.{"ble_gatts_lcl.c"},
    }},
    .soup_c_sources = &.{
        "pkg:nimble/nimble/host/util/src/addr.c",
        "pkg:nimble/nimble/host/services/bas/src/ble_svc_bas.c",
        "pkg:nimble/nimble/host/services/dis/src/ble_svc_dis.c",
        "pkg:nimble/nimble/host/services/gap/src/ble_svc_gap.c",
        "pkg:nimble/nimble/host/services/gatt/src/ble_svc_gatt.c",
        "pkg:nimble/nimble/host/store/config/src/ble_store_config.c",
        "pkg:nimble/nimble/host/store/config/src/ble_store_config_conf.c",
        "pkg:nimble/nimble/transport/src/monitor.c",
        "pkg:nimble/nimble/transport/src/transport.c",
        "pkg:nimble/porting/nimble/src/endian.c",
        "pkg:nimble/porting/nimble/src/mem.c",
        "pkg:nimble/porting/nimble/src/nimble_port.c",
        "pkg:nimble/porting/nimble/src/os_mbuf.c",
        "pkg:nimble/porting/nimble/src/os_mempool.c",
        "pkg:nimble/porting/nimble/src/os_msys.c",
    },
    .public_system_include_dirs = &.{
        "port/nimble/inc",
        "pkg:nimble/nimble/include",
        "pkg:nimble/nimble/host/include",
        "pkg:nimble/nimble/host/services/bas/include",
        "pkg:nimble/nimble/host/services/dis/include",
        "pkg:nimble/nimble/host/services/gap/include",
        "pkg:nimble/nimble/host/services/gatt/include",
        "pkg:nimble/nimble/host/store/config/include",
        "pkg:nimble/nimble/host/util/include",
        "pkg:nimble/nimble/transport/include",
        "pkg:nimble/porting/nimble/include",
    },
    .private_system_include_dirs = &.{
        "pkg:nimble/nimble/host/src",
        "pkg:nimble/nimble/host/store/config/src",
    },
    .public_defines = &.{"-DRA8_TARGET_BUILD"},
    // Undefine DEBUG for NimBLE's vendored TUs so Debug builds' -DDEBUG does
    // not expand the DEBUG log-level token inside BLE_NPL_LOG_IMPL(DEBUG).
    .soup_compile_options = &.{ "-fshort-enums", "-ffreestanding", "-DNDEBUG", "-UDEBUG" },
    .soup_force_includes = &.{"port/nimble/inc/nimble_port_alloc.h"},
    .link_options = &.{},
    .requires = &.{"rtos_tx_compat"},
    .zig_sources = &.{
        .{
            .path = "port/nimble/src/nimble_port_alloc.zig",
            .cpu = &std.Target.arm.cpu.cortex_m85,
        },
        .{
            .path = "port/nimble/src/ble_hci_ra8_ble.zig",
            .cpu = &std.Target.arm.cpu.cortex_m85,
            .c_headers = &.{
                "ble_hci_ra8_ble.h",
                "syscfg/syscfg.h",
                "os/os_mbuf.h",
                "nimble/transport.h",
                "ra8_ble.h",
                "ra8_err.h",
                "tx_api.h",
            },
        },
        .{
            .path = "port/nimble/src/nimble_npl_threadx.zig",
            .cpu = &std.Target.arm.cpu.cortex_m85,
            .c_headers = &.{
                "nimble_npl_threadx.h",
                "tx_api.h",
            },
        },
    },
    .link_objects = true,
    .app_sources = &.{},
    .app_include_dirs = &.{"port/nimble/inc"},
};

