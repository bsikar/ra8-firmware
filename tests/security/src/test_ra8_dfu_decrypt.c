/**
 * @file test_ra8_dfu_decrypt.c
 * @brief Host unit tests for the DFU decrypt-on-copy engine and ROT1 launch gate.
 *
 * @details
 * Exercises the C ABI surface declared in ``libs/ra8_dfu/inc/ra8_dfu_decrypt.h``
 * and exported by ``libs/ra8_rot``:
 *
 *  - Bit-exact golden interop vector matching ``scripts/secrets/test_dfu_image_encrypt.py``
 *    (ECIES-P256 ECDH + HKDF-SHA256 + HMAC-SHA256 + AES-128-CTR);
 *  - End-to-end good-key decrypt-on-copy to SRAM + ``ROT1`` plaintext signature
 *    verification while confirming the staged slot stays ciphertext at rest;
 *  - Wrong device key failing fast on envelope HMAC before AES-CTR runs, with
 *    SRAM completely scrubbed;
 *  - Tampered ciphertext failing ``ROT1`` plaintext verification with SRAM
 *    completely zeroized (fail-closed invariant);
 *  - Tampered ``ROT1`` signature, forged ``img_version``, and tampered ``R8EN``
 *    envelope fields (magic, version, flags, body_len, off-curve ephemeral key,
 *    reserved bytes, nonce counter, wrapped key, MAC tag) failing closed with
 *    SRAM zeroized;
 *  - Backward-compatible unencrypted signed ``[plaintext][ROT1]`` copy-to-SRAM
 *    and verification;
 *  - Multi-page 256-byte Python ``dfu_image_encrypt.py`` cross-round-trip;
 *  - Null-pointer, overlap, capacity, and vtable validation guards (MC/DC).
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */

#include <stdint.h>
#include <string.h>

#include "ra8_dfu_decrypt.h"
#include "ra8_dfu_enc_key.h"
#include "ra8_err.h"
#include "ra8_psa_crypto.h"
#include "ra8_rot.h"
#include "unity_minimal.h"

/** @brief Test sizing and version constants (zero magic numbers). */
typedef enum : uint32_t {
  k_t_golden_body_len = 64U,         /**< Golden interop payload length (4 AES blocks).  */
  k_t_multi_body_len  = 256U,        /**< Multi-page Python interop body length.         */
  k_t_img_version     = 11U,         /**< Authenticated image version bound in ROT1.     */
  k_t_key_id          = 7U,          /**< Provisioned OTP key identifier.                */
  k_t_bad_magic       = 0xDEADBEEFU, /**< Corrupt magic sentinel.                        */
  k_t_bad_version     = 2U,          /**< Unsupported envelope schema version.           */
  k_t_unknown_flags   = 0x00000003U, /**< Unrecognized envelope flag bit.                */
  k_t_tamper_body_idx = 17U,         /**< Ciphertext byte offset flipped in tamper test. */
  k_t_half_body_len   = 32U,         /**< Mismatched body_len test value.                */
} t_dec_const_t;

/** @brief Byte-level test constants and indices. */
typedef enum : uint8_t {
  k_t_zero            = 0x00U, /**< Zero byte value.                             */
  k_t_bit_flip        = 0x01U, /**< Single-bit XOR flip mask.                    */
  k_t_sentinel        = 0xA5U, /**< Pre-fill canary verifying SRAM zeroization.  */
  k_t_octet_bits      = 8U,    /**< Bits per octet for LE serialization.         */
  k_t_bad_point_tag   = 0x02U, /**< Compressed EC point prefix (rejected).       */
  k_t_last_scalar_idx = 31U,   /**< Final byte of a 32-byte scalar.              */
  k_t_last_pubkey_idx = 64U,   /**< Final byte of a 65-byte uncompressed pubkey. */
  k_t_last_iv_idx     = 15U,   /**< Final byte of 16-byte nonce_iv counter.      */
  k_t_last_mac_idx    = 31U,   /**< Final byte of 32-byte HMAC tag.              */
  k_t_multi_stride    = 41U,   /**< Stride for 256-byte Python fixture pattern.  */
  k_t_multi_bias      = 9U,    /**< Additive bias for 256-byte Python fixture.   */
  k_t_plain_stride    = 13U,   /**< Stride for plaintext compatibility fixture.  */
  k_t_plain_bias      = 5U,    /**< Additive bias for plaintext fixture.         */
  k_t_unaligned_off   = 1U,    /**< Unaligned offset for alignment guard checks. */
  k_t_overlap_off     = 16U,   /**< Partial overlap offset for overlap guard.    */
} t_dec_byte_t;

/** @brief Golden device scalar d_dev matching scripts/secrets/test_dfu_image_encrypt.py. */
static const uint8_t k_golden_d_dev[k_ra8_dfu_enc_privkey_bytes] = {
  0x3BU, 0x11U, 0x42U, 0x55U, 0x7AU, 0x89U, 0x01U, 0xCEU, 0x44U, 0x22U, 0x99U,
  0x10U, 0xABU, 0xCDU, 0xEFU, 0x01U, 0x12U, 0x34U, 0x56U, 0x78U, 0x9AU, 0xBCU,
  0xDEU, 0xF0U, 0xFEU, 0xDCU, 0xBAU, 0x98U, 0x76U, 0x54U, 0x32U, 0x10U,
};

/** @brief Representative 12-byte public-key fingerprint for OTP key sealing. */
static const uint8_t k_golden_fp[k_ra8_dfu_enc_fingerprint_bytes] = {
  0x10U,
  0x21U,
  0x32U,
  0x43U,
  0x54U,
  0x65U,
  0x76U,
  0x87U,
  0x98U,
  0xA9U,
  0xBAU,
  0xCBU,
};

/** @brief Golden 148-byte R8EN envelope matching scripts/secrets/test_dfu_image_encrypt.py. */
static const uint8_t k_golden_envelope[k_ra8_dfu_enc_envelope_bytes] = {
  /* Header: magic="R8EN", version=1, flags=1, body_len=64 */
  0x4EU,
  0x45U,
  0x38U,
  0x52U,
  0x01U,
  0x00U,
  0x00U,
  0x00U,
  0x01U,
  0x00U,
  0x00U,
  0x00U,
  0x40U,
  0x00U,
  0x00U,
  0x00U,
  /* Ephemeral P-256 public key Q_e (65 bytes) */
  0x04U,
  0x60U,
  0xFEU,
  0xD4U,
  0xBAU,
  0x25U,
  0x5AU,
  0x9DU,
  0x31U,
  0xC9U,
  0x61U,
  0xEBU,
  0x74U,
  0xC6U,
  0x35U,
  0x6DU,
  0x68U,
  0xC0U,
  0x49U,
  0xB8U,
  0x92U,
  0x3BU,
  0x61U,
  0xFAU,
  0x6CU,
  0xE6U,
  0x69U,
  0x62U,
  0x2EU,
  0x60U,
  0xF2U,
  0x9FU,
  0xB6U,
  0x79U,
  0x03U,
  0xFEU,
  0x10U,
  0x08U,
  0xB8U,
  0xBCU,
  0x99U,
  0xA4U,
  0x1AU,
  0xE9U,
  0xE9U,
  0x56U,
  0x28U,
  0xBCU,
  0x64U,
  0xF2U,
  0xF1U,
  0xB2U,
  0x0CU,
  0x2DU,
  0x7EU,
  0x9FU,
  0x51U,
  0x77U,
  0xA3U,
  0xC2U,
  0x94U,
  0xD4U,
  0x46U,
  0x22U,
  0x99U,
  /* Reserved (3 zero bytes) */
  0x00U,
  0x00U,
  0x00U,
  /* Nonce IV (12 B nonce || 4 zero counter bytes) */
  0xA0U,
  0xA1U,
  0xA2U,
  0xA3U,
  0xA4U,
  0xA5U,
  0xA6U,
  0xA7U,
  0xA8U,
  0xA9U,
  0xAAU,
  0xABU,
  0x00U,
  0x00U,
  0x00U,
  0x00U,
  /* Wrapped K_img (16 bytes) */
  0xA6U,
  0x20U,
  0x81U,
  0x34U,
  0x89U,
  0x6BU,
  0x18U,
  0x29U,
  0x31U,
  0x78U,
  0xFEU,
  0x3BU,
  0x63U,
  0x5DU,
  0xF4U,
  0x00U,
  /* HMAC-SHA256 tag over bytes [0..116) (32 bytes) */
  0x67U,
  0x05U,
  0xD1U,
  0x24U,
  0x05U,
  0xB3U,
  0x1AU,
  0x7CU,
  0x8DU,
  0x5DU,
  0x3FU,
  0x7DU,
  0x9DU,
  0xC9U,
  0x61U,
  0x89U,
  0xC1U,
  0x89U,
  0xE9U,
  0x3BU,
  0x0CU,
  0xF4U,
  0x3FU,
  0x13U,
  0xE0U,
  0xD3U,
  0x4FU,
  0xE6U,
  0x37U,
  0xDBU,
  0xFEU,
  0xF8U,
};

/** @brief Golden 64-byte plaintext matching scripts/secrets/test_dfu_image_encrypt.py. */
static const uint8_t k_golden_plaintext[k_t_golden_body_len] = {
  0x05U, 0x10U, 0x1BU, 0x26U, 0x31U, 0x3CU, 0x47U, 0x52U, 0x5DU, 0x68U, 0x73U, 0x7EU, 0x89U,
  0x94U, 0x9FU, 0xAAU, 0xB5U, 0xC0U, 0xCBU, 0xD6U, 0xE1U, 0xECU, 0xF7U, 0x02U, 0x0DU, 0x18U,
  0x23U, 0x2EU, 0x39U, 0x44U, 0x4FU, 0x5AU, 0x65U, 0x70U, 0x7BU, 0x86U, 0x91U, 0x9CU, 0xA7U,
  0xB2U, 0xBDU, 0xC8U, 0xD3U, 0xDEU, 0xE9U, 0xF4U, 0xFFU, 0x0AU, 0x15U, 0x20U, 0x2BU, 0x36U,
  0x41U, 0x4CU, 0x57U, 0x62U, 0x6DU, 0x78U, 0x83U, 0x8EU, 0x99U, 0xA4U, 0xAFU, 0xBAU,
};

/** @brief Golden 64-byte ciphertext matching scripts/secrets/test_dfu_image_encrypt.py. */
static const uint8_t k_golden_ciphertext[k_t_golden_body_len] = {
  0x9DU, 0xF8U, 0xEAU, 0x74U, 0x23U, 0x1AU, 0x7FU, 0x6EU, 0x3CU, 0x3AU, 0x62U, 0x58U, 0xA0U,
  0x01U, 0x25U, 0x02U, 0xF7U, 0xCEU, 0x43U, 0x57U, 0x15U, 0x93U, 0xA8U, 0x42U, 0xEBU, 0x71U,
  0x78U, 0x95U, 0x01U, 0x68U, 0x97U, 0x24U, 0x66U, 0x7CU, 0xFEU, 0x71U, 0x1EU, 0xF3U, 0x70U,
  0x62U, 0xB6U, 0xA4U, 0x1BU, 0xC1U, 0x7EU, 0x97U, 0xC9U, 0xB4U, 0xC4U, 0x13U, 0x61U, 0xC7U,
  0x4FU, 0xB8U, 0x04U, 0x53U, 0x32U, 0x5EU, 0xA7U, 0xB1U, 0x37U, 0x18U, 0xB2U, 0x34U,
};

/**
 * @brief 148-byte R8EN envelope produced by scripts/secrets/dfu_image_encrypt.py
 *        for a 256-byte (8-page, 16-block) payload under k_golden_d_dev with
 *        --enc-seed 0123456789abcdef0123456789abcdef.
 */
static const uint8_t k_py256_envelope[k_ra8_dfu_enc_envelope_bytes] = {
  0x4EU, 0x45U, 0x38U, 0x52U, 0x01U, 0x00U, 0x00U, 0x00U, 0x01U, 0x00U, 0x00U, 0x00U, 0x00U, 0x01U,
  0x00U, 0x00U, 0x04U, 0x3FU, 0x2DU, 0x6DU, 0x0AU, 0x38U, 0x22U, 0x57U, 0x9FU, 0x76U, 0x20U, 0xA0U,
  0xA9U, 0xCCU, 0x89U, 0x15U, 0x7EU, 0x44U, 0x51U, 0x25U, 0x60U, 0xE5U, 0xEAU, 0x2DU, 0x51U, 0xC8U,
  0xDCU, 0xCFU, 0xA2U, 0x26U, 0xA7U, 0x87U, 0x64U, 0xD9U, 0x4BU, 0xA7U, 0xECU, 0x0FU, 0xFEU, 0x6DU,
  0xB7U, 0x99U, 0x61U, 0x77U, 0x04U, 0xD3U, 0x8BU, 0x56U, 0xECU, 0xA6U, 0x1AU, 0xE7U, 0xCDU, 0xFFU,
  0x17U, 0x2EU, 0x22U, 0x65U, 0x2BU, 0xC1U, 0x82U, 0xFDU, 0x19U, 0x3EU, 0x6FU, 0x00U, 0x00U, 0x00U,
  0x30U, 0x02U, 0xD2U, 0x14U, 0x5CU, 0x5DU, 0x4CU, 0x2CU, 0x0EU, 0xA0U, 0x9DU, 0xFDU, 0x00U, 0x00U,
  0x00U, 0x00U, 0xD6U, 0xC2U, 0x2BU, 0xD9U, 0x2BU, 0xF6U, 0xEFU, 0x58U, 0xB3U, 0xD1U, 0x20U, 0x9AU,
  0x28U, 0x96U, 0xADU, 0xF6U, 0x29U, 0x92U, 0x6AU, 0x3AU, 0xDCU, 0xACU, 0xCCU, 0xC4U, 0xADU, 0xA4U,
  0xE9U, 0x41U, 0x2DU, 0xEFU, 0xB8U, 0x33U, 0x1CU, 0xE0U, 0xBAU, 0x63U, 0xBEU, 0x10U, 0xB8U, 0x54U,
  0x06U, 0x0EU, 0xE6U, 0xE9U, 0x79U, 0xA4U, 0x11U, 0xE7U,
};

/** @brief 256-byte ciphertext produced by scripts/secrets/dfu_image_encrypt.py. */
static const uint8_t k_py256_ciphertext[k_t_multi_body_len] = {
  0x4BU, 0x0CU, 0xC6U, 0xF2U, 0x11U, 0x6DU, 0x53U, 0x6CU, 0xCDU, 0xA7U, 0x64U, 0x1AU, 0x12U, 0x5AU,
  0x5BU, 0x9AU, 0x1BU, 0x6DU, 0xE7U, 0x37U, 0x64U, 0x25U, 0xC5U, 0x85U, 0xAEU, 0x19U, 0x17U, 0x3FU,
  0xE1U, 0x85U, 0xB5U, 0x95U, 0xE5U, 0x4AU, 0x11U, 0xBFU, 0xA6U, 0x3AU, 0x33U, 0x67U, 0xA9U, 0xAEU,
  0xA4U, 0xACU, 0xF3U, 0xEFU, 0x48U, 0xA7U, 0x5AU, 0xE5U, 0x41U, 0x3DU, 0xC8U, 0xB2U, 0x97U, 0x83U,
  0xFCU, 0x40U, 0x8EU, 0xB6U, 0x96U, 0x1AU, 0x18U, 0x6BU, 0x41U, 0x97U, 0x38U, 0xBEU, 0x0CU, 0xC9U,
  0x92U, 0x08U, 0x85U, 0x9CU, 0x22U, 0x23U, 0x8CU, 0x01U, 0x8AU, 0xFDU, 0x0EU, 0xC4U, 0xD0U, 0x25U,
  0x6FU, 0x77U, 0x24U, 0x41U, 0xDCU, 0xFAU, 0x47U, 0xBCU, 0x85U, 0x8FU, 0x73U, 0x23U, 0x07U, 0x7DU,
  0x6AU, 0x86U, 0x45U, 0x2DU, 0xA8U, 0x36U, 0xB5U, 0x81U, 0xD2U, 0x1FU, 0xF4U, 0x6AU, 0x7CU, 0x59U,
  0x4EU, 0xD1U, 0xD9U, 0xFCU, 0x54U, 0xB9U, 0x75U, 0x95U, 0xA4U, 0xC8U, 0xF1U, 0x37U, 0xACU, 0xF6U,
  0x75U, 0x19U, 0x2AU, 0xC6U, 0xD9U, 0x72U, 0x90U, 0x7AU, 0xD0U, 0xCFU, 0xB3U, 0xDFU, 0xF7U, 0x1FU,
  0x3BU, 0xBDU, 0xA5U, 0x4DU, 0x8EU, 0xBFU, 0x42U, 0x31U, 0xABU, 0x0AU, 0x6AU, 0x7DU, 0x09U, 0x22U,
  0xB9U, 0x99U, 0xEEU, 0xF2U, 0xCCU, 0x85U, 0x8AU, 0x26U, 0x4DU, 0x7BU, 0x87U, 0xFAU, 0x8DU, 0x5DU,
  0x4AU, 0xCBU, 0x38U, 0x7CU, 0xF1U, 0xC8U, 0xB7U, 0x5CU, 0x9AU, 0x8CU, 0xD9U, 0x03U, 0x5EU, 0x59U,
  0x15U, 0xA5U, 0x5DU, 0x8BU, 0xD0U, 0x7EU, 0xCCU, 0x7CU, 0x62U, 0xAAU, 0xF0U, 0x4BU, 0xBFU, 0xFFU,
  0x50U, 0x78U, 0xB7U, 0xD9U, 0x9DU, 0x3FU, 0x0DU, 0x5EU, 0x24U, 0x24U, 0x4EU, 0x30U, 0xD0U, 0xBBU,
  0x46U, 0xE5U, 0x71U, 0x5DU, 0xB7U, 0xF1U, 0x6FU, 0x6FU, 0x4CU, 0xBDU, 0x17U, 0xD5U, 0x05U, 0x33U,
  0xC8U, 0xF8U, 0xB3U, 0xA3U, 0x9EU, 0x7BU, 0xABU, 0xFAU, 0xDBU, 0x3FU, 0xF0U, 0x6AU, 0x41U, 0x35U,
  0x0DU, 0x30U, 0xC0U, 0x66U, 0xC7U, 0x26U, 0xFCU, 0x76U, 0x12U, 0x9AU, 0x05U, 0xC2U, 0x3FU, 0x33U,
  0x44U, 0x7FU, 0xDCU, 0xFDU,
};

/* -------------------------------------------------------------------------- */
/* Helpers */
/* -------------------------------------------------------------------------- */

/** @brief Return true iff every byte in ``buf[0..len)`` equals ``value``. */
static bool all_bytes_eq(const uint8_t* buf, uint32_t len, uint8_t value)
{
  for (uint32_t i = 0U; i < len; ++i) {
    if (buf[i] != value) {
      return false;
    }
  }
  return true;
}

/** @brief Sign ``plaintext_body`` with the off-target RoT test key into ``out``. */
static void build_signed_trailer(const uint8_t*     body,
                                 uint32_t           body_len,
                                 uint32_t           img_ver,
                                 ra8_rot_trailer_t* out)
{
  uint8_t digest[k_ra8_rot_digest_bytes] = {};
  size_t  dlen                           = 0U;
  TEST_ASSERT_EQ(k_ra8_ok,
                 ra8_psa_hash_compute(k_ra8_psa_alg_sha_256,
                                      body,
                                      (size_t)body_len,
                                      digest,
                                      sizeof(digest),
                                      &dlen));

  const uint8_t* rootkey = nullptr;
  uint32_t       rootlen = 0U;
  TEST_ASSERT_EQ(k_ra8_ok, ra8_rot_root_public_key(&rootkey, &rootlen));

  const ra8_psa_key_attr_t sattr = {
    .type  = k_ra8_psa_key_type_ecc_p256_priv,
    .alg   = k_ra8_psa_alg_ecdsa_sha_256,
    .usage = k_ra8_psa_usage_sign,
  };
  ra8_psa_key_t signer = nullptr;
  TEST_ASSERT_EQ(k_ra8_ok, ra8_psa_key_import(&signer, &sattr, rootkey, (size_t)rootlen));

  uint8_t combined[sizeof(uint32_t) + k_ra8_rot_digest_bytes] = {};
  for (uint32_t i = 0U; i < (uint32_t)sizeof(uint32_t); ++i) {
    combined[i] = (uint8_t)(img_ver >> (i * k_t_octet_bits));
  }
  memcpy(&combined[sizeof(uint32_t)], digest, sizeof(digest));

  uint8_t bound[k_ra8_rot_digest_bytes] = {};
  size_t  bound_len                     = 0U;
  TEST_ASSERT_EQ(k_ra8_ok,
                 ra8_psa_hash_compute(k_ra8_psa_alg_sha_256,
                                      combined,
                                      sizeof(combined),
                                      bound,
                                      sizeof(bound),
                                      &bound_len));

  uint8_t sig[k_ra8_rot_sig_bytes] = {};
  size_t  siglen                   = 0U;
  TEST_ASSERT_EQ(k_ra8_ok,
                 ra8_psa_sign_hash(signer,
                                   k_ra8_psa_alg_ecdsa_sha_256,
                                   bound,
                                   sizeof(bound),
                                   sig,
                                   sizeof(sig),
                                   &siglen));
  (void)ra8_psa_key_destroy(signer);

  *out             = (ra8_rot_trailer_t){};
  out->magic       = (uint32_t)k_ra8_rot_trailer_magic;
  out->version     = (uint32_t)k_ra8_rot_version;
  out->img_version = img_ver;
  out->body_len    = body_len;
  out->sig_len     = (uint32_t)siglen;
  memcpy(out->digest, digest, sizeof(digest));
  memcpy(out->sig, sig, siglen);
}

/** @brief Provision ``scalar32`` into the off-target host Extra-MRAM OTP shadow. */
static void provision_host_key(const uint8_t* scalar32)
{
  ra8_dfu_enc_key_reset_host_otp();
  ra8_dfu_enc_key_record_t rec = {};
  TEST_ASSERT_EQ(k_ra8_ok,
                 ra8_dfu_enc_key_record_seal((uint32_t)k_t_key_id,
                                             (uint32_t)k_ra8_dfu_enc_flag_ecies_p256,
                                             scalar32,
                                             k_golden_fp,
                                             &rec));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_dfu_enc_key_provision_otp(&rec));
  ra8_dfu_enc_key_record_zeroize(&rec);
}

/** @brief Pack ``[ciphertext][R8EN][ROT1(plaintext)]`` into ``out_slot``. */
static void build_golden_encrypted_slot(uint8_t* out_slot)
{
  memcpy(out_slot, k_golden_ciphertext, (size_t)k_t_golden_body_len);
  memcpy(out_slot + k_t_golden_body_len, k_golden_envelope, (size_t)k_ra8_dfu_enc_envelope_bytes);

  ra8_rot_trailer_t trailer = {};
  build_signed_trailer(k_golden_plaintext,
                       (uint32_t)k_t_golden_body_len,
                       (uint32_t)k_t_img_version,
                       &trailer);
  memcpy(out_slot + k_t_golden_body_len + k_ra8_dfu_enc_envelope_bytes, &trailer, sizeof(trailer));
}

/* -------------------------------------------------------------------------- */
/* Test cases */
/* -------------------------------------------------------------------------- */

/**
 * @brief Golden vector bit-exact interop matching scripts/secrets/test_dfu_image_encrypt.py.
 */
static void test_golden_interop_vector(void)
{
  TEST_BEGIN("ra8_dfu_decrypt: golden ECIES-P256 + AES-128-CTR interop vector");

  ra8_dfu_enc_envelope_t env = {};
  memcpy(&env, k_golden_envelope, sizeof(env));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_dfu_enc_envelope_validate(&env, (uint32_t)k_t_golden_body_len));

  uint8_t recovered[k_t_golden_body_len] = {};
  memset(recovered, (int)k_t_sentinel, sizeof(recovered));
  TEST_ASSERT_EQ(k_ra8_ok,
                 ra8_dfu_decrypt_body_with_key(k_golden_ciphertext,
                                               (uint32_t)k_t_golden_body_len,
                                               &env,
                                               k_golden_d_dev,
                                               recovered));
  TEST_ASSERT_EQ(0, memcmp(recovered, k_golden_plaintext, sizeof(recovered)));

  TEST_END("ra8_dfu_decrypt: golden ECIES-P256 + AES-128-CTR interop vector");
}

/**
 * @brief Good key decrypts directly to SRAM, verifies ROT1, and keeps slot ciphertext.
 */
static void test_good_key_decrypt_copy_and_verify(void)
{
  TEST_BEGIN("ra8_dfu_decrypt: good key decrypt-to-SRAM + ROT1 verify PASS");

  provision_host_key(k_golden_d_dev);

  alignas(4)
    uint8_t slot[k_t_golden_body_len + k_ra8_dfu_enc_envelope_bytes + sizeof(ra8_rot_trailer_t)] =
      {};
  build_golden_encrypted_slot(slot);

  uint8_t slot_snapshot[sizeof(slot)] = {};
  memcpy(slot_snapshot, slot, sizeof(slot));

  uint8_t  sram_dst[k_t_golden_body_len] = {};
  uint32_t img_ver                       = 0U;
  memset(sram_dst, (int)k_t_sentinel, sizeof(sram_dst));

  TEST_ASSERT_EQ(k_ra8_ok,
                 ra8_dfu_decrypt_copy_and_verify(slot,
                                                 (uint32_t)k_t_golden_body_len,
                                                 sram_dst,
                                                 sizeof(sram_dst),
                                                 nullptr,
                                                 &img_ver));
  TEST_ASSERT_EQ((uint32_t)k_t_img_version, img_ver);
  TEST_ASSERT_EQ(0, memcmp(sram_dst, k_golden_plaintext, sizeof(sram_dst)));
  /* Source MRAM slot MUST remain untouched ciphertext at rest. */
  TEST_ASSERT_EQ(0, memcmp(slot, slot_snapshot, sizeof(slot)));

  ra8_dfu_enc_key_reset_host_otp();
  TEST_END("ra8_dfu_decrypt: good key decrypt-to-SRAM + ROT1 verify PASS");
}

/**
 * @brief Wrong device key fails fast on HMAC and leaves SRAM zeroized.
 */
static void test_wrong_key_fails_fast_and_scrubs_sram(void)
{
  TEST_BEGIN("ra8_dfu_decrypt: wrong key -> HMAC fail + SRAM scrubbed");

  uint8_t wrong_scalar[k_ra8_dfu_enc_privkey_bytes] = {};
  memcpy(wrong_scalar, k_golden_d_dev, sizeof(wrong_scalar));
  wrong_scalar[k_t_last_scalar_idx] ^= (uint8_t)k_t_bit_flip;
  provision_host_key(wrong_scalar);

  alignas(4)
    uint8_t slot[k_t_golden_body_len + k_ra8_dfu_enc_envelope_bytes + sizeof(ra8_rot_trailer_t)] =
      {};
  build_golden_encrypted_slot(slot);

  uint8_t  sram_dst[k_t_golden_body_len] = {};
  uint32_t img_ver                       = (uint32_t)k_t_bad_magic;
  memset(sram_dst, (int)k_t_sentinel, sizeof(sram_dst));

  TEST_ASSERT_EQ(k_ra8_err_checksum_mismatch,
                 ra8_dfu_decrypt_copy_and_verify(slot,
                                                 (uint32_t)k_t_golden_body_len,
                                                 sram_dst,
                                                 sizeof(sram_dst),
                                                 nullptr,
                                                 &img_ver));
  TEST_ASSERT_EQ((uint32_t)k_t_bad_magic, img_ver);
  TEST_ASSERT(all_bytes_eq(sram_dst, (uint32_t)sizeof(sram_dst), (uint8_t)k_t_zero));

  ra8_dfu_enc_key_reset_host_otp();
  TEST_END("ra8_dfu_decrypt: wrong key -> HMAC fail + SRAM scrubbed");
}

/**
 * @brief Tampered ciphertext fails ROT1 verify and zeroizes the entire SRAM buffer.
 */
static void test_tampered_ciphertext_fails_rot_and_scrubs_sram(void)
{
  TEST_BEGIN("ra8_dfu_decrypt: tampered ciphertext -> ROT1 fail + SRAM scrubbed");

  provision_host_key(k_golden_d_dev);

  alignas(4)
    uint8_t slot[k_t_golden_body_len + k_ra8_dfu_enc_envelope_bytes + sizeof(ra8_rot_trailer_t)] =
      {};
  build_golden_encrypted_slot(slot);
  slot[k_t_tamper_body_idx] ^= (uint8_t)k_t_bit_flip;

  uint8_t  sram_dst[k_t_golden_body_len] = {};
  uint32_t img_ver                       = 0U;
  memset(sram_dst, (int)k_t_sentinel, sizeof(sram_dst));

  TEST_ASSERT_EQ(k_ra8_err_checksum_mismatch,
                 ra8_dfu_decrypt_copy_and_verify(slot,
                                                 (uint32_t)k_t_golden_body_len,
                                                 sram_dst,
                                                 sizeof(sram_dst),
                                                 nullptr,
                                                 &img_ver));
  TEST_ASSERT_EQ(0U, img_ver);
  /* Fail-closed invariant: decrypted corrupted plaintext MUST be wiped from SRAM. */
  TEST_ASSERT(all_bytes_eq(sram_dst, (uint32_t)sizeof(sram_dst), (uint8_t)k_t_zero));

  ra8_dfu_enc_key_reset_host_otp();
  TEST_END("ra8_dfu_decrypt: tampered ciphertext -> ROT1 fail + SRAM scrubbed");
}

/**
 * @brief Tampered ROT1 signature or forged img_version fails and scrubs SRAM.
 */
static void test_tampered_rot_signature_and_version_scrub_sram(void)
{
  TEST_BEGIN("ra8_dfu_decrypt: tampered ROT1 sig / forged version -> SRAM scrubbed");

  provision_host_key(k_golden_d_dev);

  alignas(4)
    uint8_t slot[k_t_golden_body_len + k_ra8_dfu_enc_envelope_bytes + sizeof(ra8_rot_trailer_t)] =
      {};
  build_golden_encrypted_slot(slot);

  const uint32_t rot_off = (uint32_t)k_t_golden_body_len + (uint32_t)k_ra8_dfu_enc_envelope_bytes;
  uint8_t        sram_dst[k_t_golden_body_len] = {};

  /* 1. Flip one byte in ROT1.sig -> k_ra8_err_crc_mismatch + SRAM zeroed. */
  slot[rot_off + (uint32_t)offsetof(ra8_rot_trailer_t, sig)] ^= (uint8_t)k_t_bit_flip;
  memset(sram_dst, (int)k_t_sentinel, sizeof(sram_dst));
  TEST_ASSERT_EQ(k_ra8_err_crc_mismatch,
                 ra8_dfu_decrypt_copy_and_verify(slot,
                                                 (uint32_t)k_t_golden_body_len,
                                                 sram_dst,
                                                 sizeof(sram_dst),
                                                 nullptr,
                                                 nullptr));
  TEST_ASSERT(all_bytes_eq(sram_dst, (uint32_t)sizeof(sram_dst), (uint8_t)k_t_zero));
  slot[rot_off + (uint32_t)offsetof(ra8_rot_trailer_t, sig)] ^= (uint8_t)k_t_bit_flip;

  /* 2. Forge ROT1.img_version -> k_ra8_err_crc_mismatch + SRAM zeroed. */
  slot[rot_off + (uint32_t)offsetof(ra8_rot_trailer_t, img_version)] ^= (uint8_t)k_t_bit_flip;
  memset(sram_dst, (int)k_t_sentinel, sizeof(sram_dst));
  TEST_ASSERT_EQ(k_ra8_err_crc_mismatch,
                 ra8_dfu_decrypt_copy_and_verify(slot,
                                                 (uint32_t)k_t_golden_body_len,
                                                 sram_dst,
                                                 sizeof(sram_dst),
                                                 nullptr,
                                                 nullptr));
  TEST_ASSERT(all_bytes_eq(sram_dst, (uint32_t)sizeof(sram_dst), (uint8_t)k_t_zero));

  ra8_dfu_enc_key_reset_host_otp();
  TEST_END("ra8_dfu_decrypt: tampered ROT1 sig / forged version -> SRAM scrubbed");
}

/**
 * @brief Tampered R8EN envelope header, point, nonce, wrapped key, and MAC fail closed (MC/DC).
 *
 * @par MC/DC:
 * Covers every structural and cryptographic gate in ``ra8_dfu_enc_envelope_validate``
 * and ``ra8_dfu_decrypt_copy_and_verify``:
 * - V1: valid envelope -> ``k_ra8_ok`` (control)
 * - V2: bad magic -> ``k_ra8_err_validation_failed``
 * - V3: bad version -> ``k_ra8_err_validation_failed``
 * - V4: zero / unknown flags -> ``k_ra8_err_validation_failed``
 * - V5: body_len mismatch / zero / > MAX -> ``k_ra8_err_invalid_size``
 * - V6: bad ephem_pubkey prefix (0x02) -> ``k_ra8_err_validation_failed``
 * - V7: off-curve ephem_pubkey -> ``k_ra8_err_validation_failed``
 * - V8: non-zero reserved byte -> ``k_ra8_err_validation_failed``
 * - V9: non-zero CTR initial counter -> ``k_ra8_err_validation_failed``
 * - V10: flipped wrapped_key / mac_tag -> ``k_ra8_err_checksum_mismatch``
 */
static void test_tampered_envelope_and_mcdc(void)
{
  TEST_BEGIN("ra8_dfu_decrypt: tampered R8EN envelope + validation (MC/DC)");

  provision_host_key(k_golden_d_dev);

  ra8_dfu_enc_envelope_t good_env = {};
  memcpy(&good_env, k_golden_envelope, sizeof(good_env));
  TEST_ASSERT_EQ(k_ra8_err_null_ptr,
                 ra8_dfu_enc_envelope_validate(nullptr, (uint32_t)k_t_golden_body_len));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_dfu_enc_envelope_validate(&good_env, (uint32_t)k_t_golden_body_len));

  ra8_dfu_enc_envelope_t bad = good_env;
  bad.magic                  = (uint32_t)k_t_bad_magic;
  TEST_ASSERT_EQ(k_ra8_err_validation_failed,
                 ra8_dfu_enc_envelope_validate(&bad, (uint32_t)k_t_golden_body_len));

  bad         = good_env;
  bad.version = (uint32_t)k_t_bad_version;
  TEST_ASSERT_EQ(k_ra8_err_validation_failed,
                 ra8_dfu_enc_envelope_validate(&bad, (uint32_t)k_t_golden_body_len));

  bad       = good_env;
  bad.flags = 0U;
  TEST_ASSERT_EQ(k_ra8_err_validation_failed,
                 ra8_dfu_enc_envelope_validate(&bad, (uint32_t)k_t_golden_body_len));

  bad       = good_env;
  bad.flags = (uint32_t)k_t_unknown_flags;
  TEST_ASSERT_EQ(k_ra8_err_validation_failed,
                 ra8_dfu_enc_envelope_validate(&bad, (uint32_t)k_t_golden_body_len));

  bad          = good_env;
  bad.body_len = (uint32_t)k_t_half_body_len;
  TEST_ASSERT_EQ(k_ra8_err_invalid_size,
                 ra8_dfu_enc_envelope_validate(&bad, (uint32_t)k_t_golden_body_len));
  TEST_ASSERT_EQ(k_ra8_err_invalid_size, ra8_dfu_enc_envelope_validate(&good_env, 0U));
  TEST_ASSERT_EQ(k_ra8_err_invalid_size,
                 ra8_dfu_enc_envelope_validate(&good_env, (uint32_t)k_ra8_rot_body_max + 1U));

  bad                 = good_env;
  bad.ephem_pubkey[0] = (uint8_t)k_t_bad_point_tag;
  TEST_ASSERT_EQ(k_ra8_err_validation_failed,
                 ra8_dfu_enc_envelope_validate(&bad, (uint32_t)k_t_golden_body_len));

  bad             = good_env;
  bad.reserved[0] = (uint8_t)k_t_bit_flip;
  TEST_ASSERT_EQ(k_ra8_err_validation_failed,
                 ra8_dfu_enc_envelope_validate(&bad, (uint32_t)k_t_golden_body_len));

  bad                           = good_env;
  bad.nonce_iv[k_t_last_iv_idx] = (uint8_t)k_t_bit_flip;
  TEST_ASSERT_EQ(k_ra8_err_validation_failed,
                 ra8_dfu_enc_envelope_validate(&bad, (uint32_t)k_t_golden_body_len));

  /* End-to-end tampered envelope through copy_and_verify scrubs SRAM. */
  alignas(4)
    uint8_t slot[k_t_golden_body_len + k_ra8_dfu_enc_envelope_bytes + sizeof(ra8_rot_trailer_t)] =
      {};
  uint8_t sram_dst[k_t_golden_body_len] = {};

  /* Off-curve ephemeral pubkey. */
  build_golden_encrypted_slot(slot);
  slot[k_t_golden_body_len + offsetof(ra8_dfu_enc_envelope_t, ephem_pubkey) +
       k_t_last_pubkey_idx] ^= (uint8_t)k_t_bit_flip;
  memset(sram_dst, (int)k_t_sentinel, sizeof(sram_dst));
  TEST_ASSERT_EQ(k_ra8_err_validation_failed,
                 ra8_dfu_decrypt_copy_and_verify(slot,
                                                 (uint32_t)k_t_golden_body_len,
                                                 sram_dst,
                                                 sizeof(sram_dst),
                                                 nullptr,
                                                 nullptr));
  TEST_ASSERT(all_bytes_eq(sram_dst, (uint32_t)sizeof(sram_dst), (uint8_t)k_t_zero));

  /* Tampered wrapped_key -> HMAC mismatch. */
  build_golden_encrypted_slot(slot);
  slot[k_t_golden_body_len + offsetof(ra8_dfu_enc_envelope_t, wrapped_key)] ^=
    (uint8_t)k_t_bit_flip;
  memset(sram_dst, (int)k_t_sentinel, sizeof(sram_dst));
  TEST_ASSERT_EQ(k_ra8_err_checksum_mismatch,
                 ra8_dfu_decrypt_copy_and_verify(slot,
                                                 (uint32_t)k_t_golden_body_len,
                                                 sram_dst,
                                                 sizeof(sram_dst),
                                                 nullptr,
                                                 nullptr));
  TEST_ASSERT(all_bytes_eq(sram_dst, (uint32_t)sizeof(sram_dst), (uint8_t)k_t_zero));

  /* Tampered mac_tag -> HMAC mismatch. */
  build_golden_encrypted_slot(slot);
  slot[k_t_golden_body_len + offsetof(ra8_dfu_enc_envelope_t, mac_tag) + k_t_last_mac_idx] ^=
    (uint8_t)k_t_bit_flip;
  memset(sram_dst, (int)k_t_sentinel, sizeof(sram_dst));
  TEST_ASSERT_EQ(k_ra8_err_checksum_mismatch,
                 ra8_dfu_decrypt_copy_and_verify(slot,
                                                 (uint32_t)k_t_golden_body_len,
                                                 sram_dst,
                                                 sizeof(sram_dst),
                                                 nullptr,
                                                 nullptr));
  TEST_ASSERT(all_bytes_eq(sram_dst, (uint32_t)sizeof(sram_dst), (uint8_t)k_t_zero));

  ra8_dfu_enc_key_reset_host_otp();
  TEST_END("ra8_dfu_decrypt: tampered R8EN envelope + validation (MC/DC)");
}

/**
 * @brief Unprovisioned device key fails closed with k_ra8_err_not_found and scrubs SRAM.
 */
static void test_unprovisioned_key_fails_closed(void)
{
  TEST_BEGIN("ra8_dfu_decrypt: unprovisioned key -> fail-closed + SRAM scrubbed");

  ra8_dfu_enc_key_reset_host_otp();

  alignas(4)
    uint8_t slot[k_t_golden_body_len + k_ra8_dfu_enc_envelope_bytes + sizeof(ra8_rot_trailer_t)] =
      {};
  build_golden_encrypted_slot(slot);

  uint8_t sram_dst[k_t_golden_body_len] = {};
  memset(sram_dst, (int)k_t_sentinel, sizeof(sram_dst));

  TEST_ASSERT_EQ(k_ra8_err_not_found,
                 ra8_dfu_decrypt_copy_and_verify(slot,
                                                 (uint32_t)k_t_golden_body_len,
                                                 sram_dst,
                                                 sizeof(sram_dst),
                                                 nullptr,
                                                 nullptr));
  TEST_ASSERT(all_bytes_eq(sram_dst, (uint32_t)sizeof(sram_dst), (uint8_t)k_t_zero));

  TEST_END("ra8_dfu_decrypt: unprovisioned key -> fail-closed + SRAM scrubbed");
}

/**
 * @brief Backward-compatible unencrypted signed [plaintext][ROT1] images copy & verify.
 */
static void test_unencrypted_plaintext_backward_compat(void)
{
  TEST_BEGIN("ra8_dfu_decrypt: unencrypted [plaintext][ROT1] backward compatibility");

  /* Even with NO device decryption key provisioned, plaintext signed images work. */
  ra8_dfu_enc_key_reset_host_otp();

  alignas(4) uint8_t slot[k_t_golden_body_len + sizeof(ra8_rot_trailer_t)] = {};
  for (uint32_t i = 0U; i < (uint32_t)k_t_golden_body_len; ++i) {
    slot[i] = (uint8_t)((i * (uint32_t)k_t_plain_stride) + (uint32_t)k_t_plain_bias);
  }
  ra8_rot_trailer_t trailer = {};
  build_signed_trailer(slot, (uint32_t)k_t_golden_body_len, (uint32_t)k_t_img_version, &trailer);
  memcpy(slot + k_t_golden_body_len, &trailer, sizeof(trailer));

  TEST_ASSERT_EQ(k_ra8_dfu_img_kind_plaintext,
                 ra8_dfu_enc_classify_image(slot, (uint32_t)k_t_golden_body_len));
  TEST_ASSERT(ra8_dfu_enc_rot_trailer_after(slot, (uint32_t)k_t_golden_body_len) ==
              (const ra8_rot_trailer_t*)(slot + k_t_golden_body_len));

  uint8_t  sram_dst[k_t_golden_body_len] = {};
  uint32_t img_ver                       = 0U;
  memset(sram_dst, (int)k_t_sentinel, sizeof(sram_dst));

  TEST_ASSERT_EQ(k_ra8_ok,
                 ra8_dfu_decrypt_copy_and_verify(slot,
                                                 (uint32_t)k_t_golden_body_len,
                                                 sram_dst,
                                                 sizeof(sram_dst),
                                                 nullptr,
                                                 &img_ver));
  TEST_ASSERT_EQ((uint32_t)k_t_img_version, img_ver);
  TEST_ASSERT_EQ(0, memcmp(sram_dst, slot, sizeof(sram_dst)));

  /* Tampered plaintext fails and scrubs SRAM. */
  slot[0] ^= (uint8_t)k_t_bit_flip;
  memset(sram_dst, (int)k_t_sentinel, sizeof(sram_dst));
  TEST_ASSERT_EQ(k_ra8_err_checksum_mismatch,
                 ra8_dfu_decrypt_copy_and_verify(slot,
                                                 (uint32_t)k_t_golden_body_len,
                                                 sram_dst,
                                                 sizeof(sram_dst),
                                                 nullptr,
                                                 nullptr));
  TEST_ASSERT(all_bytes_eq(sram_dst, (uint32_t)sizeof(sram_dst), (uint8_t)k_t_zero));

  TEST_END("ra8_dfu_decrypt: unencrypted [plaintext][ROT1] backward compatibility");
}

/**
 * @brief Multi-page 256-byte blob encrypted by scripts/secrets/dfu_image_encrypt.py recovers bit-exact.
 */
static void test_python_cross_roundtrip_256b(void)
{
  TEST_BEGIN("ra8_dfu_decrypt: Python dfu_image_encrypt.py 256-byte cross-round-trip");

  provision_host_key(k_golden_d_dev);

  uint8_t expected_pt[k_t_multi_body_len] = {};
  for (uint32_t i = 0U; i < (uint32_t)k_t_multi_body_len; ++i) {
    expected_pt[i] = (uint8_t)((i * (uint32_t)k_t_multi_stride) + (uint32_t)k_t_multi_bias);
  }

  alignas(4)
    uint8_t slot[k_t_multi_body_len + k_ra8_dfu_enc_envelope_bytes + sizeof(ra8_rot_trailer_t)] =
      {};
  memcpy(slot, k_py256_ciphertext, (size_t)k_t_multi_body_len);
  memcpy(slot + k_t_multi_body_len, k_py256_envelope, (size_t)k_ra8_dfu_enc_envelope_bytes);

  ra8_rot_trailer_t trailer = {};
  build_signed_trailer(expected_pt,
                       (uint32_t)k_t_multi_body_len,
                       (uint32_t)k_t_img_version,
                       &trailer);
  memcpy(slot + k_t_multi_body_len + k_ra8_dfu_enc_envelope_bytes, &trailer, sizeof(trailer));

  uint8_t  sram_dst[k_t_multi_body_len] = {};
  uint32_t img_ver                      = 0U;
  memset(sram_dst, (int)k_t_sentinel, sizeof(sram_dst));

  TEST_ASSERT_EQ(k_ra8_ok,
                 ra8_dfu_decrypt_copy_and_verify(slot,
                                                 (uint32_t)k_t_multi_body_len,
                                                 sram_dst,
                                                 sizeof(sram_dst),
                                                 nullptr,
                                                 &img_ver));
  TEST_ASSERT_EQ((uint32_t)k_t_img_version, img_ver);
  TEST_ASSERT_EQ(0, memcmp(sram_dst, expected_pt, sizeof(expected_pt)));

  ra8_dfu_enc_key_reset_host_otp();
  TEST_END("ra8_dfu_decrypt: Python dfu_image_encrypt.py 256-byte cross-round-trip");
}

/**
 * @brief Guard checks: NULLs, overlaps, capacity, alignment, crypto vtable, and zeroize (MC/DC).
 *
 * @par MC/DC:
 * Exercises every NULL, size, overlap, and trailer-helper guard independently:
 * - ``ra8_dfu_decrypt_copy_and_verify``: NULL slot_base, NULL run_dst, body_len=0,
 *   run_dst_cap < body_len, overlapping buffers, unknown trailer magic;
 * - ``ra8_dfu_decrypt_body_with_key``: each NULL pointer + overlap;
 * - ``ra8_dfu_decrypt_set_crypto``: partial-NULL vtable rejected, NULL clears cleanly;
 * - ``ra8_dfu_enc_classify_image`` / ``envelope_after`` / ``rot_trailer_after`` / ``zeroize``.
 */
static void test_guards_and_helpers_mcdc(void)
{
  TEST_BEGIN("ra8_dfu_decrypt: guards, overlap, vtable, and helpers (MC/DC)");

  alignas(4)
    uint8_t slot[k_t_golden_body_len + k_ra8_dfu_enc_envelope_bytes + sizeof(ra8_rot_trailer_t)] =
      {};
  build_golden_encrypted_slot(slot);

  uint8_t dst[k_t_golden_body_len] = {};

  /* Classifier + layout helpers. */
  TEST_ASSERT_EQ(k_ra8_dfu_img_kind_unknown,
                 ra8_dfu_enc_classify_image(nullptr, (uint32_t)k_t_golden_body_len));
  TEST_ASSERT_EQ(k_ra8_dfu_img_kind_unknown, ra8_dfu_enc_classify_image(slot, 0U));
  TEST_ASSERT_EQ(k_ra8_dfu_img_kind_encrypted,
                 ra8_dfu_enc_classify_image(slot, (uint32_t)k_t_golden_body_len));
  TEST_ASSERT(ra8_dfu_enc_envelope_after(nullptr, (uint32_t)k_t_golden_body_len) == nullptr);
  TEST_ASSERT(ra8_dfu_enc_envelope_after(slot, 0U) == nullptr);
  TEST_ASSERT(ra8_dfu_enc_envelope_after(slot, (uint32_t)k_t_golden_body_len) ==
              (const ra8_dfu_enc_envelope_t*)(slot + k_t_golden_body_len));
  TEST_ASSERT(
    ra8_dfu_enc_rot_trailer_after(slot, (uint32_t)k_t_golden_body_len) ==
    (const ra8_rot_trailer_t*)(slot + k_t_golden_body_len + k_ra8_dfu_enc_envelope_bytes));

  /* copy_and_verify NULL, size, overlap, and unknown magic guards. */
  TEST_ASSERT_EQ(k_ra8_err_null_ptr,
                 ra8_dfu_decrypt_copy_and_verify(nullptr,
                                                 (uint32_t)k_t_golden_body_len,
                                                 dst,
                                                 sizeof(dst),
                                                 nullptr,
                                                 nullptr));
  TEST_ASSERT_EQ(k_ra8_err_null_ptr,
                 ra8_dfu_decrypt_copy_and_verify(slot,
                                                 (uint32_t)k_t_golden_body_len,
                                                 nullptr,
                                                 sizeof(dst),
                                                 nullptr,
                                                 nullptr));
  TEST_ASSERT_EQ(k_ra8_err_invalid_size,
                 ra8_dfu_decrypt_copy_and_verify(slot, 0U, dst, sizeof(dst), nullptr, nullptr));
  TEST_ASSERT_EQ(k_ra8_err_invalid_size,
                 ra8_dfu_decrypt_copy_and_verify(slot,
                                                 (uint32_t)k_t_golden_body_len,
                                                 dst,
                                                 (uint32_t)k_t_half_body_len,
                                                 nullptr,
                                                 nullptr));
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg,
                 ra8_dfu_decrypt_copy_and_verify(slot,
                                                 (uint32_t)k_t_golden_body_len,
                                                 slot + k_t_overlap_off,
                                                 (uint32_t)k_t_golden_body_len,
                                                 nullptr,
                                                 nullptr));

  /* Unknown trailer magic fails and scrubs dst. */
  uint8_t bad_slot[k_t_golden_body_len + sizeof(uint32_t)] = {};
  memset(dst, (int)k_t_sentinel, sizeof(dst));
  TEST_ASSERT_EQ(k_ra8_err_validation_failed,
                 ra8_dfu_decrypt_copy_and_verify(bad_slot,
                                                 (uint32_t)k_t_golden_body_len,
                                                 dst,
                                                 sizeof(dst),
                                                 nullptr,
                                                 nullptr));
  TEST_ASSERT(all_bytes_eq(dst, (uint32_t)sizeof(dst), (uint8_t)k_t_zero));

  /* decrypt_body_with_key NULL and overlap guards. */
  ra8_dfu_enc_envelope_t env = {};
  memcpy(&env, k_golden_envelope, sizeof(env));
  TEST_ASSERT_EQ(k_ra8_err_null_ptr,
                 ra8_dfu_decrypt_body_with_key(nullptr,
                                               (uint32_t)k_t_golden_body_len,
                                               &env,
                                               k_golden_d_dev,
                                               dst));
  TEST_ASSERT_EQ(k_ra8_err_null_ptr,
                 ra8_dfu_decrypt_body_with_key(k_golden_ciphertext,
                                               (uint32_t)k_t_golden_body_len,
                                               nullptr,
                                               k_golden_d_dev,
                                               dst));
  TEST_ASSERT_EQ(k_ra8_err_null_ptr,
                 ra8_dfu_decrypt_body_with_key(k_golden_ciphertext,
                                               (uint32_t)k_t_golden_body_len,
                                               &env,
                                               nullptr,
                                               dst));
  TEST_ASSERT_EQ(k_ra8_err_null_ptr,
                 ra8_dfu_decrypt_body_with_key(k_golden_ciphertext,
                                               (uint32_t)k_t_golden_body_len,
                                               &env,
                                               k_golden_d_dev,
                                               nullptr));
  TEST_ASSERT_EQ(
    k_ra8_err_invalid_arg,
    ra8_dfu_decrypt_body_with_key(slot, (uint32_t)k_t_golden_body_len, &env, k_golden_d_dev, slot));

  /* set_crypto rejects incomplete vtable and allows NULL reset. */
  const ra8_dfu_decrypt_crypto_t partial = {};
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, ra8_dfu_decrypt_set_crypto(&partial));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_dfu_decrypt_set_crypto(nullptr));

  /* Unaligned envelope_after returns nullptr; zeroize handles NULL, zero len, and normal buf. */
  TEST_ASSERT(ra8_dfu_enc_envelope_after(slot + k_t_unaligned_off, (uint32_t)k_t_golden_body_len) ==
              nullptr);
  ra8_dfu_decrypt_zeroize(nullptr, (uint32_t)k_t_golden_body_len);
  memset(dst, (int)k_t_sentinel, sizeof(dst));
  ra8_dfu_decrypt_zeroize(dst, 0U);
  TEST_ASSERT(all_bytes_eq(dst, (uint32_t)sizeof(dst), (uint8_t)k_t_sentinel));
  ra8_dfu_decrypt_zeroize(dst, (uint32_t)sizeof(dst));
  TEST_ASSERT(all_bytes_eq(dst, (uint32_t)sizeof(dst), (uint8_t)k_t_zero));

  TEST_END("ra8_dfu_decrypt: guards, overlap, vtable, and helpers (MC/DC)");
}

/** @brief Opt-in dev-key reader callback returning a sealed dev-only golden record. */
static ra8_err_t read_golden_dev_key(ra8_dfu_enc_key_record_t* out_record)
{
  if (out_record == nullptr) {
    return k_ra8_err_null_ptr;
  }
  return ra8_dfu_enc_key_record_seal((uint32_t)k_t_key_id,
                                     (uint32_t)k_ra8_dfu_enc_flag_ecies_p256 |
                                       (uint32_t)k_ra8_dfu_enc_flag_dev_only,
                                     k_golden_d_dev,
                                     k_golden_fp,
                                     out_record);
}

/**
 * @brief Registered opt-in dev key provider decrypts without OTP, and NULL clears back to default.
 */
static void test_registered_dev_key_provider(void)
{
  TEST_BEGIN("ra8_dfu_decrypt: registered dev key provider opt-in + reset");

  ra8_dfu_enc_key_reset_host_otp();

  alignas(4)
    uint8_t slot[k_t_golden_body_len + k_ra8_dfu_enc_envelope_bytes + sizeof(ra8_rot_trailer_t)] =
      {};
  build_golden_encrypted_slot(slot);

  const ra8_dfu_enc_key_provider_t* const def = ra8_dfu_enc_key_default_provider();
  const ra8_dfu_enc_key_provider_t        dev = {
    .read_rsip = def->read_rsip,
    .read_otp  = def->read_otp,
    .read_dev  = read_golden_dev_key,
    .allow_dev = 1U,
    .reserved0 = 0U,
    .reserved1 = 0U,
    .reserved2 = 0U,
  };

  TEST_ASSERT_EQ(k_ra8_ok, ra8_dfu_decrypt_set_key_provider(&dev));

  uint8_t  sram_dst[k_t_golden_body_len] = {};
  uint32_t img_ver                       = 0U;
  memset(sram_dst, (int)k_t_sentinel, sizeof(sram_dst));
  TEST_ASSERT_EQ(k_ra8_ok,
                 ra8_dfu_decrypt_copy_and_verify(slot,
                                                 (uint32_t)k_t_golden_body_len,
                                                 sram_dst,
                                                 sizeof(sram_dst),
                                                 nullptr,
                                                 &img_ver));
  TEST_ASSERT_EQ((uint32_t)k_t_img_version, img_ver);
  TEST_ASSERT_EQ(0, memcmp(sram_dst, k_golden_plaintext, sizeof(sram_dst)));

  /* Clearing the override restores the immutable default provider (unprovisioned OTP -> fail). */
  TEST_ASSERT_EQ(k_ra8_ok, ra8_dfu_decrypt_set_key_provider(nullptr));
  memset(sram_dst, (int)k_t_sentinel, sizeof(sram_dst));
  TEST_ASSERT_EQ(k_ra8_err_not_found,
                 ra8_dfu_decrypt_copy_and_verify(slot,
                                                 (uint32_t)k_t_golden_body_len,
                                                 sram_dst,
                                                 sizeof(sram_dst),
                                                 nullptr,
                                                 nullptr));
  TEST_ASSERT(all_bytes_eq(sram_dst, (uint32_t)sizeof(sram_dst), (uint8_t)k_t_zero));

  TEST_END("ra8_dfu_decrypt: registered dev key provider opt-in + reset");
}

int main(void)
{
  (void)ra8_psa_crypto_init();

  test_golden_interop_vector();
  test_good_key_decrypt_copy_and_verify();
  test_wrong_key_fails_fast_and_scrubs_sram();
  test_tampered_ciphertext_fails_rot_and_scrubs_sram();
  test_tampered_rot_signature_and_version_scrub_sram();
  test_tampered_envelope_and_mcdc();
  test_unprovisioned_key_fails_closed();
  test_unencrypted_plaintext_backward_compat();
  test_python_cross_roundtrip_256b();
  test_guards_and_helpers_mcdc();
  test_registered_dev_key_provider();
  return 0;
}
