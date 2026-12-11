//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Additional vendored middleware (`USES`) records for the root Zig build
//! graph, split out of middleware.zig to keep each file well below the
//! repository line-count ceiling.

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
    .requires = &.{"threadx"},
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
    .private_include_dirs = &.{},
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
    .requires = &.{"threadx"},
    .link_objects = true,
    .app_sources = &.{
        "port/esp-hosted/src/ra8_esp_hosted_c6link.c",
        "port/esp-hosted/src/ra8_esp_hosted_fmt.c",
        "port/esp-hosted/src/ra8_esp_hosted_gpio.c",
        "port/esp-hosted/src/ra8_esp_hosted_gpio_edge.c",
        "port/esp-hosted/src/ra8_esp_hosted_log.c",
        "port/esp-hosted/src/ra8_esp_hosted_osi.c",
        "port/esp-hosted/src/ra8_esp_hosted_osi_absent.c",
        "port/esp-hosted/src/ra8_esp_hosted_pins.c",
        "port/esp-hosted/src/ra8_esp_hosted_port.c",
        "port/esp-hosted/src/ra8_esp_hosted_rtos.c",
        "port/esp-hosted/src/ra8_esp_hosted_rtos_pool.c",
        "port/esp-hosted/src/ra8_esp_hosted_rtos_sync.c",
        "port/esp-hosted/src/ra8_esp_hosted_spi.c",
    },
    .app_include_dirs = &.{
        "port/esp-hosted/inc",
        "port/esp-hosted/inc/idf_compat",
        "port/esp-hosted/src",
        "libs/ra8_io/inc",
        "libs/ra8_c6link/inc",
    },
    .zig_libraries = &.{"ra8_io"},
};
