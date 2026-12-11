/**
 * @file examples/ek_ra8d2/hw_validated/hil/dfu_bootloader/src/dfu_decrypt_crypto.c
 * @brief Bootloader TF-PSA-Crypto backend for ECIES-P256 ECDH and AES-128-CTR.
 *
 * @par Tag
 * [Ring 6 / APP] {World: S}
 *
 * @details
 * Bridges the bootloader's trimmed TF-PSA-Crypto archive (`tfpsa_dfu`, compiled
 * with `tf_psa_crypto_config_dfu.h` and `p256-m`) and `ra8_rsip_sha256` into
 * the `ra8_dfu_decrypt_crypto_t` dependency-injection vtable consumed by
 * `libs/ra8_rot`. Calls `p256_ecdh_shared_secret` and `mbedtls_aes_crypt_ctr`
 * directly so `--gc-sections` drops the generic PSA multi-cipher / key-pair
 * dispatch wrappers and keeps even Debug (`-O0 -g3`) builds inside the 128 KiB
 * bootloader MRAM bank. Every transient key schedule, counter block, and
 * keystream buffer is zeroized via `mbedtls_platform_zeroize` before return.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */

#include "dfu_decrypt_crypto.h"

#include <stddef.h>
#include <stdint.h>
#include <string.h>

#include "psa/crypto.h"
#define MBEDTLS_DECLARE_PRIVATE_IDENTIFIERS
#include "mbedtls/platform_util.h"
#include "mbedtls/private/aes.h"
#include "p256-m.h"
#include "ra8_attributes.h"
#include "ra8_dfu_decrypt.h"
#include "ra8_dfu_enc_key.h"
#include "ra8_err.h"
#include "ra8_rsip.h"

#ifdef RA8_DFU_ENC_DEV_KEY_OPT_IN
#ifdef RA8_PRODUCTION_BUILD
#error "Development DFU decryption key opt-in is forbidden in production builds"
#endif
#include RA8_DFU_ENC_DEV_KEY_HEADER
#endif

/** @brief Bit-width constants for AES-128 key schedule setup. */
typedef enum : uint16_t {
  k_blc_aes128_bits = 128U, /**< AES-128 symmetric key width in bits. */
} blc_crypto_bits_t;

/** @brief Uncompressed SEC1 P-256 public-key prefix constants. */
typedef enum : uint8_t {
  k_blc_sec1_tag_idx          = 0U,    /**< Index of SEC1 format tag byte.       */
  k_blc_sec1_xy_offset        = 1U,    /**< Byte offset of raw X||Y in SEC1 key. */
  k_blc_sec1_uncompressed_tag = 0x04U, /**< Uncompressed SEC1 EC point tag.      */
} blc_sec1_const_t;

RA8_INTERNAL static ra8_err_t
blc_p256m_ecdh(const uint8_t* priv_scalar32, const uint8_t* peer_pubkey65, uint8_t* out_shared32)
{
  if ((priv_scalar32 == nullptr) || (peer_pubkey65 == nullptr) || (out_shared32 == nullptr)) {
    return k_ra8_err_null_ptr;
  }
  if (peer_pubkey65[k_blc_sec1_tag_idx] != (uint8_t)k_blc_sec1_uncompressed_tag) {
    return k_ra8_err_validation_failed;
  }

  /* p256_ecdh_shared_secret expects raw 64-byte big-endian X||Y without the 0x04 SEC1 prefix. */
  const int rc = p256_ecdh_shared_secret(out_shared32,
                                         priv_scalar32,
                                         peer_pubkey65 + (uint8_t)k_blc_sec1_xy_offset);
  if (rc == P256_SUCCESS) {
    return k_ra8_ok;
  }
  if ((rc == P256_INVALID_PUBKEY) || (rc == P256_INVALID_PRIVKEY)) {
    return k_ra8_err_validation_failed;
  }
  return k_ra8_err_hw_error;
}

RA8_INTERNAL static ra8_err_t blc_tfpsa_aes128_ctr(const uint8_t* key16,
                                                   const uint8_t* iv16,
                                                   const uint8_t* in,
                                                   uint8_t*       out,
                                                   uint32_t       len)
{
  if ((key16 == nullptr) || (iv16 == nullptr) || (in == nullptr) || (out == nullptr)) {
    return k_ra8_err_null_ptr;
  }
  if (len == 0U) {
    return k_ra8_ok;
  }

  mbedtls_aes_context ctx;
  mbedtls_aes_init(&ctx);

  uint8_t nonce_ctr[k_ra8_dfu_enc_nonce_iv_bytes]    = {};
  uint8_t stream_block[k_ra8_dfu_enc_nonce_iv_bytes] = {};
  memcpy(nonce_ctr, iv16, sizeof(nonce_ctr));

  size_t nc_off = 0U;
  int    rc     = mbedtls_aes_setkey_enc(&ctx, key16, (unsigned int)k_blc_aes128_bits);
  if (rc == 0) {
    rc = mbedtls_aes_crypt_ctr(&ctx, (size_t)len, &nc_off, nonce_ctr, stream_block, in, out);
  }

  mbedtls_platform_zeroize(stream_block, sizeof(stream_block));
  mbedtls_platform_zeroize(nonce_ctr, sizeof(nonce_ctr));
  mbedtls_aes_free(&ctx);

  return (rc == 0) ? k_ra8_ok : k_ra8_err_hw_error;
}

RA8_INTERNAL static ra8_err_t
blc_rsip_sha256_oneshot(const uint8_t* data, uint32_t len, uint8_t* out32)
{
  static const uint8_t s_empty_byte = 0U;
  if (out32 == nullptr) {
    return k_ra8_err_null_ptr;
  }
  return ra8_rsip_sha256((data == nullptr) ? &s_empty_byte : data, len, out32);
}

#ifdef RA8_DFU_ENC_DEV_KEY_OPT_IN
RA8_INTERNAL static ra8_err_t blc_read_dev_enc_key(ra8_dfu_enc_key_record_t* out_record)
{
  if (out_record == nullptr) {
    return k_ra8_err_null_ptr;
  }
  *out_record = k_ra8_dfu_enc_dev_key_record;
  return k_ra8_ok;
}
#endif

const ra8_dfu_enc_key_provider_t* blc_decrypt_key_provider(void)
{
#ifdef RA8_DFU_ENC_DEV_KEY_OPT_IN
  static ra8_dfu_enc_key_provider_t s_blc_dev_provider = {};
  if (s_blc_dev_provider.read_dev == nullptr) {
    const ra8_dfu_enc_key_provider_t* const def = ra8_dfu_enc_key_default_provider();
    s_blc_dev_provider                          = *def;
    /* Opt-in non-OTP dev-key bench builds bypass General Purpose OTP so
     * pre-existing board OTP contents never fail-closed the dev key load. */
    s_blc_dev_provider.read_otp  = nullptr;
    s_blc_dev_provider.read_dev  = blc_read_dev_enc_key;
    s_blc_dev_provider.allow_dev = 1U;
  }
  return &s_blc_dev_provider;
#else
  return ra8_dfu_enc_key_default_provider();
#endif
}

ra8_err_t blc_decrypt_crypto_attach(void)
{
  static const ra8_dfu_decrypt_crypto_t k_blc_decrypt_crypto = {
    .ecdh_p256  = blc_p256m_ecdh,
    .aes128_ctr = blc_tfpsa_aes128_ctr,
    .sha256     = blc_rsip_sha256_oneshot,
  };
  const ra8_err_t crypto_err = ra8_dfu_decrypt_set_crypto(&k_blc_decrypt_crypto);
  if (crypto_err != k_ra8_ok) {
    return crypto_err;
  }
#ifdef RA8_DFU_ENC_DEV_KEY_OPT_IN
  return ra8_dfu_decrypt_set_key_provider(blc_decrypt_key_provider());
#else
  return k_ra8_ok;
#endif
}
