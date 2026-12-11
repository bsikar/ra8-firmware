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
