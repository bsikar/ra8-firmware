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
    .soup_c_dirs = &.{},
    .soup_asm_dirs = &.{},
    .replaced_basenames = &.{},
    .project_sources = &.{},
    .private_include_dirs = &.{},
    .public_include_dirs = &.{"gen:ra8_zig_tls:tls_headers"},
    .public_system_include_dirs = &.{"gen:ra8_zig_tls:tls_headers"},
    .public_defines = &.{
        "-DMBEDTLS_CONFIG_FILE=<mbedtls_config.h>",
        "-DTF_PSA_CRYPTO_CONFIG_FILE=<tf_psa_crypto_config.h>",
    },
    .link_options = &.{},
    .link_objects = true,
    .zig_archives = &.{
        .{ .dep = "ra8_zig_tls", .artifact = "ra8_zig_tls_compat" },
        .{ .dep = "ra8_zig_tls", .artifact = "ra8_zig_tls_mbedtls" },
    },
};

/// Espressif esp-hosted-mcu host driver + protobuf-c over ThreadX and the
/// RA8 SPI port, matching cmake/esp_hosted.cmake and port/esp-hosted/CMakeLists.txt.
pub const esp_hosted = Middleware{
    .name = "esp_hosted",
    .soup_c_dirs = &.{},
    .soup_asm_dirs = &.{},
    .replaced_basenames = &.{},
    .project_sources = &.{},
    .private_include_dirs = &.{},
    .public_include_dirs = &.{},
    .soup_c_sources = &.{},
    .public_system_include_dirs = &.{
        "gen:ra8_zig_c6proto:c6proto_headers",
        "gen:ra8_zig_c6proto:c6proto_idf_headers",
        "arch/armv8m/inc",
        "libs/ra8_core/inc",
        "libs/ra8_check/inc",
        "libs/ra8_board_ek_ra8d2/inc",
        "libs/ra8_io/inc",
        "libs/ra8_c6link/inc",
        "soc/ra8/inc",
    },
    .public_defines = &.{},
    .private_defines = &.{},
    .link_options = &.{},
    .requires = &.{"rtos_tx_compat"},
    .link_objects = true,
    .zig_archives = &.{
        .{ .dep = "ra8_zig_c6proto", .artifact = "ra8_zig_c6proto_compat" },
        .{ .dep = "ra8_zig_c6proto", .artifact = "ra8_esp_hosted_port" },
    },
    .app_include_dirs = &.{
        "gen:ra8_zig_c6proto:c6proto_headers",
        "gen:ra8_zig_c6proto:c6proto_idf_headers",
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
