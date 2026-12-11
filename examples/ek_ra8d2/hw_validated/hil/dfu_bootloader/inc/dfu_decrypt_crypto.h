/**
 * @file examples/ek_ra8d2/hw_validated/hil/dfu_bootloader/inc/dfu_decrypt_crypto.h
 * @brief Bootloader TF-PSA-Crypto adapter binding ECIES-P256 ECDH and AES-128-CTR.
 *
 * @par Tag
 * [Ring 6 / APP] {World: S}
 *
 * @details
 * Exposes a single initialization hook called once from ``dfu_bootloader`` boot
 * bring-up after ``ra8_psa_crypto_init()`` to bind the bootloader's trimmed
 * TF-PSA-Crypto ``p256-m`` ECDH driver, AES-128-CTR cipher driver, and
 * ``ra8_rsip_sha256`` digest engine into ::ra8_dfu_decrypt_set_crypto.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */

#pragma once

#ifdef __cplusplus
extern "C" {
#endif

#include "ra8_err.h"

/**
 * @brief Register the bootloader's TF-PSA-Crypto decryption callbacks.
 *
 * @details
 * Installs the static ::ra8_dfu_decrypt_crypto_t vtable backed by
 * ``psa_raw_key_agreement(PSA_ALG_ECDH, ...)`` (``p256-m``),
 * ``psa_cipher_decrypt_*`` (``PSA_ALG_CTR``), and ``ra8_rsip_sha256`` into
 * ``libs/ra8_rot`` via ::ra8_dfu_decrypt_set_crypto.
 *
 * @return ``ra8_err_t`` outcome propagated from ::ra8_dfu_decrypt_set_crypto.
 * @retval k_ra8_ok Decryption crypto backend registered.
 *
 * @pre ``ra8_psa_crypto_init()`` has succeeded.
 * @pre Called once during single-threaded boot initialization.
 * @post ``ra8_dfu_launch`` and ``ra8_dfu_decrypt_copy_and_verify`` can decrypt
 *       ``R8EN`` encrypted slot images on target silicon.
 * @post No secret key material is allocated or retained by this call.
 *
 * @note Not thread-safe; single-threaded boot init only.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t blc_decrypt_crypto_attach(void);

#ifdef __cplusplus
}
#endif
