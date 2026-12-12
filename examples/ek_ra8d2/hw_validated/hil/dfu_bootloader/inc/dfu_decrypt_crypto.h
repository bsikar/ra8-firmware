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

#include "ra8_dfu_enc_key.h"
#include "ra8_err.h"

/**
 * @brief Register the bootloader's TF-PSA-Crypto decryption callbacks.
 *
 * @details
 * Installs the static ::ra8_dfu_decrypt_crypto_t vtable backed by
 * ``p256_ecdh_shared_secret`` (``p256-m``), ``mbedtls_aes_crypt_ctr``
 * (forward-only AES-128-CTR), and ``ra8_rsip_sha256`` into ``libs/ra8_rot``
 * via ::ra8_dfu_decrypt_set_crypto. When compiled with the opt-in bench flag
 * ``RA8_DFU_ENC_DEV_KEY_OPT_IN``, also registers the development key-storage
 * provider via ::ra8_dfu_decrypt_set_key_provider so EIL/HIL runs never write
 * permanent Extra-MRAM OTP.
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

/**
 * @brief Return the active bootloader device-decryption key provider.
 *
 * @details
 * Returns ::ra8_dfu_enc_key_default_provider (``allow_dev == 0``, RSIP ->
 * Extra-MRAM OTP) in all standard and production builds. When compiled with
 * ``RA8_DFU_ENC_DEV_KEY_OPT_IN`` and ``RA8_DFU_ENC_DEV_KEY_HEADER``, returns a
 * static provider that bypasses Extra-MRAM OTP (``read_otp == nullptr``) and
 * enables the opt-in development key (``allow_dev == 1``) backed by the
 * generated header so bench runs do not depend on virgin GP-OTP state.
 *
 * @return Non-NULL pointer to a static-lifetime ::ra8_dfu_enc_key_provider_t.
 * @retval non-NULL Active key-storage provider for this bootloader build.
 *
 * @pre Called on the single-threaded Secure boot path.
 * @pre Caller does not free or mutate the returned struct.
 * @post In non-opt-in builds, ``allow_dev == 0`` and ``read_dev == nullptr``.
 * @post No secret scalar bytes are copied or logged by this call.
 *
 * @note Not thread-safe; single-threaded boot init only.
 * @since 0.1.0
 */
const ra8_dfu_enc_key_provider_t* blc_decrypt_key_provider(void);

#ifdef __cplusplus
}
#endif
