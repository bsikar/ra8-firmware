/**
 * @file tf_psa_crypto_config_dfu.h
 * @brief Bootloader-only tf-psa-crypto configuration: just the mechanisms the
 *        DFU launch gate verifies and decrypts with
 *
 * @par Tag
 * [Ring 3 / App] {World: S}
 *
 * @details
 * `dfu_bootloader` links against a 128 KB MRAM bank (`MRAM_LENGTH 128K`), and
 * it was compiling the entire default tf-psa-crypto mechanism suite to do it.
 * Measured from the link map of a Debug build, of the 221450 B of `.text` +
 * `.rodata` that survived `--gc-sections`, 136770 B (62%) was tf-psa-crypto:
 * RSA, FFDH, J-PAKE, MD5, RIPEMD-160, SHA-1, SHA-512, all four SHA-3
 * variants, SHAKE, ARIA, Camellia, ChaCha20-Poly1305 and nine ECC curves,
 * none of which this image can reach. `ra8_hal` was never a factor:
 * `--gc-sections` already discards 295016 B of it and keeps only 26002 B.
 *
 * Replacing the multi-curve built-in `ecp`/`ecdsa`/`bignum` stack with
 * `p256-m` and omitting unused AES-GCM, `MBEDTLS_PK_*`, `MBEDTLS_ASN1_*`, and
 * `MBEDTLS_MD_C` modules eliminates unused code and attack surface so even a
 * Debug (`-O0 -g3`) build fits inside the 128 KB bootloader bank.
 *
 * The launch gate (`ra8_dfu_launch`) requires strictly three mechanisms:
 *  - ECDSA-P256 verification over SHA-256 (`ra8_rot_verify_image`, backed by
 *    the compact PSA `p256-m` driver);
 *  - ECDH-P256 shared-secret derivation (`p256_ecdh_shared_secret` from the
 *    same linked `p256-m` driver without pulling built-in `ecp`/`bignum` or
 *    PSA key-pair dispatch);
 *  - AES-128-CTR forward-only stream cipher (`PSA_WANT_KEY_TYPE_AES` +
 *    `PSA_WANT_ALG_CTR` with `MBEDTLS_AES_FEWER_TABLES`,
 *    `MBEDTLS_AES_ONLY_128_BIT_KEY_LENGTH`, and
 *    `MBEDTLS_BLOCK_CIPHER_NO_DECRYPT` to omit 192/256-bit key schedules and
 *    inverse-cipher decrypt tables).
 *
 * Why this is app-local and not a trim of `port/mbedtls/inc`: that
 * configuration is shared by every mbedtls consumer in the tree
 * (`secure_boot_hil` and the PSA HIL apps among them), which legitimately
 * need the wider suite. Narrowing it there to fit one bootloader would
 * silently remove mechanisms from apps that use them. The bank constraint
 * belongs to this app, so the configuration does too.
 *
 * The platform and builtin-driver sub-headers are included unchanged; only
 * the mechanism selection differs from `tf_psa_crypto_config.h`, whose
 * include guard this header deliberately reuses so the two can never both
 * be active in one translation unit.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */

#ifndef PSA_CRYPTO_CONFIG_H
/** @brief PSA CRYPTO CONFIG h. */
#define PSA_CRYPTO_CONFIG_H

/** @brief Vendor ABI version stamp, identical to the shared configuration. */
#define TF_PSA_CRYPTO_CONFIG_VERSION (0x01000000)

/* ---- Mechanisms the DFU launch gate actually verifies and decrypts with --
 * ECDSA-P256 over SHA-256 for ROT1 signature verification (p256-m also
 * supplies p256_ecdh_shared_secret for ECIES-P256 key unwrapping), plus
 * AES-128-CTR only for R8EN content-key unwrap and copy-to-run decryption. */
#define PSA_WANT_ALG_SHA_256             (1)
#define PSA_WANT_ALG_ECDSA               (1)
#define PSA_WANT_ECC_SECP_R1_256         (1)
#define PSA_WANT_KEY_TYPE_ECC_PUBLIC_KEY (1)
#define PSA_WANT_KEY_TYPE_AES            (1)
#define PSA_WANT_ALG_CTR                 (1)

/* ---- PSA core and platform options -------------------------------------
 * Minimal PSA verify + AES-128-CTR surface: p256-m handles SECP256R1 ECDSA
 * verify and ECDH without pulling multi-curve builtin ecp/bignum, PK, or
 * ASN.1; forward-only 128-bit AES-CTR drops 192/256-bit key schedules and
 * decrypt tables; MBEDTLS_SHA256_SMALLER trims software SHA-256 alongside
 * fail-closed external RNG (src/psa_verify_rng.c). */
#define MBEDTLS_PSA_CRYPTO_C
#define MBEDTLS_PSA_CRYPTO_EXTERNAL_RNG
#define MBEDTLS_PSA_P256M_DRIVER_ENABLED
#define MBEDTLS_SHA256_SMALLER
#define MBEDTLS_AES_FEWER_TABLES
#define MBEDTLS_AES_ONLY_128_BIT_KEY_LENGTH
#define MBEDTLS_BLOCK_CIPHER_NO_DECRYPT

#include "tf_psa_crypto_config_drivers.h"
#include "tf_psa_crypto_config_platform.h"

#endif /* PSA_CRYPTO_CONFIG_H */
