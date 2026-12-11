/**
 * @file test_ra8_dfu_enc_key.c
 * @brief Host unit tests for the DFU device image-decryption key slot API.
 *
 * @details
 * Exercises the C ABI surface declared in ``libs/ra8_dfu/inc/ra8_dfu_enc_key.h``
 * and exported by ``libs/ra8_rot``:
 *
 *  - NIST P-256 private scalar validation (valid bounds ``[1, n - 1]`` vs
 *    zero, all-0xFF, ``n``, and ``n + 1``);
 *  - 64-byte OTP record sealing, validation, blank (all-0xFF / all-0x00)
 *    detection, and bad magic / version / flags / CRC / scalar rejection;
 *  - Three-tier key-slot resolution (RSIP -> Extra-MRAM OTP -> opt-in dev
 *    fallback), verifying strict precedence and fail-closed behavior whenever
 *    RSIP or OTP storage is corrupt;
 *  - One-time OTP provisioning (success + refusal to overwrite an already
 *    provisioned slot);
 *  - Volatile RAM zeroization of transient key slots and record buffers.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */

#include <stdint.h>

#include "ra8_dfu_enc_key.h"
#include "ra8_err.h"
#include "unity_minimal.h"

/** @brief Test constants and sentinels (zero magic numbers). */
typedef enum : uint32_t {
  k_t_key_id_otp    = 101U,        /**< Key identifier for OTP fixtures.          */
  k_t_key_id_dev    = 202U,        /**< Key identifier for dev-fallback fixtures. */
  k_t_key_id_rsip   = 303U,        /**< Key identifier for RSIP-slot fixtures.    */
  k_t_slot_id       = 0U,          /**< Default logical key-slot index.           */
  k_t_bad_magic     = 0xDEADBEEFU, /**< Corrupted record magic sentinel.          */
  k_t_bad_version   = 2U,          /**< Unsupported record schema revision.       */
  k_t_unknown_flags = 0x00000005U, /**< Unrecognized flag bit alongside P-256.    */
} t_enc_const_t;

/** @brief Byte-level test constants and sentinels. */
typedef enum : uint8_t {
  k_t_byte_zero        = 0x00U, /**< Zero byte value.                         */
  k_t_byte_one         = 0x01U, /**< Unit scalar LSB / bit-flip mask.         */
  k_t_byte_erased      = 0xFFU, /**< Erased Extra-MRAM OTP byte.              */
  k_t_byte_sentinel    = 0xA5U, /**< Pre-fill canary for no-write assertions. */
  k_t_allow_dev_no     = 0U,    /**< Dev fallback forbidden.                  */
  k_t_allow_dev_yes    = 1U,    /**< Dev fallback permitted.                  */
  k_t_allow_dev_bogus  = 2U,    /**< Invalid boolean ABI value.               */
  k_t_scalar_last_idx  = 31U,   /**< Final byte index of a 32-byte scalar.    */
  k_t_scalar_first_idx = 0U,    /**< Leading byte index of a 32-byte scalar.  */
} t_enc_byte_t;

/** @brief NIST P-256 group order n (big-endian, FIPS 186-4). */
static const uint8_t k_p256_order_be[k_ra8_dfu_enc_privkey_bytes] = {
  0xFFU, 0xFFU, 0xFFU, 0xFFU, 0x00U, 0x00U, 0x00U, 0x00U, 0xFFU, 0xFFU, 0xFFU,
  0xFFU, 0xFFU, 0xFFU, 0xFFU, 0xFFU, 0xBCU, 0xE6U, 0xFAU, 0xADU, 0xA7U, 0x17U,
  0x9EU, 0x84U, 0xF3U, 0xB9U, 0xCAU, 0xC2U, 0xFCU, 0x63U, 0x25U, 0x51U,
};

/** @brief Deterministic valid P-256 private scalar for OTP fixtures. */
static const uint8_t k_valid_scalar_otp[k_ra8_dfu_enc_privkey_bytes] = {
  0x2AU, 0x19U, 0x4BU, 0x7CU, 0x8DU, 0x9EU, 0xAFU, 0x01U, 0x12U, 0x23U, 0x34U,
  0x45U, 0x56U, 0x67U, 0x78U, 0x89U, 0x9AU, 0xABU, 0xBCU, 0xCDU, 0xDEU, 0xEFU,
  0x10U, 0x20U, 0x30U, 0x40U, 0x50U, 0x60U, 0x70U, 0x80U, 0x90U, 0xA1U,
};

/** @brief Deterministic valid P-256 private scalar for dev-fallback fixtures. */
static const uint8_t k_valid_scalar_dev[k_ra8_dfu_enc_privkey_bytes] = {
  0x55U, 0x11U, 0x22U, 0x33U, 0x44U, 0x66U, 0x77U, 0x88U, 0x99U, 0xAAU, 0xBBU,
  0xCCU, 0xDDU, 0xEEU, 0x0FU, 0x1EU, 0x2DU, 0x3CU, 0x4BU, 0x5AU, 0x69U, 0x78U,
  0x87U, 0x96U, 0xA5U, 0xB4U, 0xC3U, 0xD2U, 0xE1U, 0xF0U, 0x13U, 0x27U,
};

/** @brief Representative 12-byte SHA-256(Q_dev) prefix for OTP fixtures. */
static const uint8_t k_fp_otp[k_ra8_dfu_enc_fingerprint_bytes] = {
  0x01U,
  0x02U,
  0x03U,
  0x04U,
  0x05U,
  0x06U,
  0x07U,
  0x08U,
  0x09U,
  0x0AU,
  0x0BU,
  0x0CU,
};

/** @brief Representative 12-byte SHA-256(Q_dev) prefix for dev fixtures. */
static const uint8_t k_fp_dev[k_ra8_dfu_enc_fingerprint_bytes] = {
  0xD1U,
  0xD2U,
  0xD3U,
  0xD4U,
  0xD5U,
  0xD6U,
  0xD7U,
  0xD8U,
  0xD9U,
  0xDAU,
  0xDBU,
  0xDCU,
};

/* -------------------------------------------------------------------------- */
/* Mock provider callbacks */
/* -------------------------------------------------------------------------- */

static ra8_err_t                s_mock_rsip_err = k_ra8_err_not_supported;
static ra8_dfu_enc_key_slot_t   s_mock_rsip_slot;
static ra8_err_t                s_mock_otp_err = k_ra8_err_not_found;
static ra8_dfu_enc_key_record_t s_mock_otp_rec;
static ra8_err_t                s_mock_dev_err = k_ra8_err_not_found;
static ra8_dfu_enc_key_record_t s_mock_dev_rec;

/** @brief Mock RSIP slot reader returning scripted error or slot. */
static ra8_err_t mock_read_rsip(uint32_t slot_id, ra8_dfu_enc_key_slot_t* out_slot)
{
  (void)slot_id;
  if (out_slot == nullptr) {
    return k_ra8_err_null_ptr;
  }
  if (s_mock_rsip_err == k_ra8_ok) {
    *out_slot = s_mock_rsip_slot;
  }
  return s_mock_rsip_err;
}

/** @brief Mock OTP record reader returning scripted error or record. */
static ra8_err_t mock_read_otp(ra8_dfu_enc_key_record_t* out_record)
{
  if (out_record == nullptr) {
    return k_ra8_err_null_ptr;
  }
  if (s_mock_otp_err == k_ra8_ok) {
    *out_record = s_mock_otp_rec;
  }
  return s_mock_otp_err;
}

/** @brief Mock dev-key reader returning scripted error or record. */
static ra8_err_t mock_read_dev(ra8_dfu_enc_key_record_t* out_record)
{
  if (out_record == nullptr) {
    return k_ra8_err_null_ptr;
  }
  if (s_mock_dev_err == k_ra8_ok) {
    *out_record = s_mock_dev_rec;
  }
  return s_mock_dev_err;
}

/** @brief Fill byte buffer with a single constant value. */
static void fill_bytes(uint8_t* buf, uint32_t len, uint8_t value)
{
  for (uint32_t i = 0U; i < len; ++i) {
    buf[i] = value;
  }
}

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

/** @brief Return true iff two byte spans of length ``len`` match identically. */
static bool bytes_eq(const uint8_t* a, const uint8_t* b, uint32_t len)
{
  for (uint32_t i = 0U; i < len; ++i) {
    if (a[i] != b[i]) {
      return false;
    }
  }
  return true;
}

/* -------------------------------------------------------------------------- */
/* Test cases */
/* -------------------------------------------------------------------------- */

/**
 * @brief Validate NIST P-256 private scalar bounds ``1 <= d < n`` (MC/DC).
 *
 * @par MC/DC:
 * Decision: ``all_zero || all_ff || !(scalar < n)`` (3 conditions, ``||``).
 * - V1: F,F,F (scalar = 1, typical, n - 1) -> false -> ``k_ra8_ok`` (control)
 * - V2: T,F,F (scalar = all 0x00)          -> true  -> ``k_ra8_err_validation_failed``
 * - V3: F,T,T (scalar = all 0xFF)          -> true  -> ``k_ra8_err_validation_failed``
 * - V4: F,F,T (scalar = n, scalar = n + 1) -> true  -> ``k_ra8_err_validation_failed``
 * Plus NULL guard (``k_ra8_err_null_ptr``).
 */
static void test_scalar_validation_mcdc(void)
{
  TEST_BEGIN("ra8_dfu_enc_key: P-256 scalar bounds (MC/DC)");

  TEST_ASSERT_EQ(k_ra8_err_null_ptr, ra8_dfu_enc_key_validate_scalar(nullptr));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_dfu_enc_key_validate_scalar(k_valid_scalar_otp));

  uint8_t one[k_ra8_dfu_enc_privkey_bytes] = {};
  one[k_t_scalar_last_idx]                 = (uint8_t)k_t_byte_one;
  TEST_ASSERT_EQ(k_ra8_ok, ra8_dfu_enc_key_validate_scalar(one));

  uint8_t n_minus_1[k_ra8_dfu_enc_privkey_bytes] = {};
  for (uint32_t i = 0U; i < (uint32_t)k_ra8_dfu_enc_privkey_bytes; ++i) {
    n_minus_1[i] = k_p256_order_be[i];
  }
  n_minus_1[k_t_scalar_last_idx] = (uint8_t)(n_minus_1[k_t_scalar_last_idx] - 1U);
  TEST_ASSERT_EQ(k_ra8_ok, ra8_dfu_enc_key_validate_scalar(n_minus_1));

  uint8_t all_zero[k_ra8_dfu_enc_privkey_bytes] = {};
  TEST_ASSERT_EQ(k_ra8_err_validation_failed, ra8_dfu_enc_key_validate_scalar(all_zero));

  uint8_t all_ff[k_ra8_dfu_enc_privkey_bytes] = {};
  fill_bytes(all_ff, (uint32_t)k_ra8_dfu_enc_privkey_bytes, (uint8_t)k_t_byte_erased);
  TEST_ASSERT_EQ(k_ra8_err_validation_failed, ra8_dfu_enc_key_validate_scalar(all_ff));

  TEST_ASSERT_EQ(k_ra8_err_validation_failed, ra8_dfu_enc_key_validate_scalar(k_p256_order_be));

  uint8_t n_plus_1[k_ra8_dfu_enc_privkey_bytes] = {};
  for (uint32_t i = 0U; i < (uint32_t)k_ra8_dfu_enc_privkey_bytes; ++i) {
    n_plus_1[i] = k_p256_order_be[i];
  }
  n_plus_1[k_t_scalar_last_idx] = (uint8_t)(n_plus_1[k_t_scalar_last_idx] + 1U);
  TEST_ASSERT_EQ(k_ra8_err_validation_failed, ra8_dfu_enc_key_validate_scalar(n_plus_1));

  TEST_END("ra8_dfu_enc_key: P-256 scalar bounds (MC/DC)");
}

/**
 * @brief Seal, validate, and reject blank/corrupt 64-byte OTP records (MC/DC).
 *
 * @par MC/DC:
 * Decision: ``magic != MAGIC || version != VERSION`` and blank check
 * ``all_ff || all_00`` plus CRC32 and scalar gates.
 * - V1: valid sealed record -> ``k_ra8_ok``
 * - V2: all-0xFF blank -> ``k_ra8_err_not_found``
 * - V3: all-0x00 blank -> ``k_ra8_err_not_found``
 * - V4: bad magic / bad version / bad flags -> ``k_ra8_err_validation_failed``
 * - V5: bit-flip in payload -> ``k_ra8_err_crc_mismatch``
 */
static void test_record_seal_and_validate_mcdc(void)
{
  TEST_BEGIN("ra8_dfu_enc_key: record seal + validation (MC/DC)");

  ra8_dfu_enc_key_record_t rec = {};
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, ra8_dfu_enc_key_record_validate(nullptr));
  TEST_ASSERT_EQ(k_ra8_err_null_ptr,
                 ra8_dfu_enc_key_record_seal(k_t_key_id_otp,
                                             k_ra8_dfu_enc_flag_ecies_p256,
                                             k_valid_scalar_otp,
                                             k_fp_otp,
                                             nullptr));
  TEST_ASSERT_EQ(k_ra8_err_null_ptr,
                 ra8_dfu_enc_key_record_seal(k_t_key_id_otp,
                                             k_ra8_dfu_enc_flag_ecies_p256,
                                             nullptr,
                                             k_fp_otp,
                                             &rec));
  TEST_ASSERT_EQ(k_ra8_err_null_ptr,
                 ra8_dfu_enc_key_record_seal(k_t_key_id_otp,
                                             k_ra8_dfu_enc_flag_ecies_p256,
                                             k_valid_scalar_otp,
                                             nullptr,
                                             &rec));

  /* Blank all-00 and all-FF records return k_ra8_err_not_found. */
  TEST_ASSERT_EQ(k_ra8_err_not_found, ra8_dfu_enc_key_record_validate(&rec));
  fill_bytes((uint8_t*)&rec, (uint32_t)sizeof(rec), (uint8_t)k_t_byte_erased);
  TEST_ASSERT_EQ(k_ra8_err_not_found, ra8_dfu_enc_key_record_validate(&rec));

  /* Sealing with bad flags or invalid scalar leaves output untouched. */
  fill_bytes((uint8_t*)&rec, (uint32_t)sizeof(rec), (uint8_t)k_t_byte_sentinel);
  TEST_ASSERT_EQ(k_ra8_err_validation_failed,
                 ra8_dfu_enc_key_record_seal(k_t_key_id_otp,
                                             k_ra8_dfu_enc_flag_none,
                                             k_valid_scalar_otp,
                                             k_fp_otp,
                                             &rec));
  TEST_ASSERT(
    all_bytes_eq((const uint8_t*)&rec, (uint32_t)sizeof(rec), (uint8_t)k_t_byte_sentinel));
  TEST_ASSERT_EQ(k_ra8_err_validation_failed,
                 ra8_dfu_enc_key_record_seal(k_t_key_id_otp,
                                             k_t_unknown_flags,
                                             k_valid_scalar_otp,
                                             k_fp_otp,
                                             &rec));
  TEST_ASSERT_EQ(k_ra8_err_validation_failed,
                 ra8_dfu_enc_key_record_seal(k_t_key_id_otp,
                                             k_ra8_dfu_enc_flag_ecies_p256,
                                             k_p256_order_be,
                                             k_fp_otp,
                                             &rec));

  /* Valid seal + validate. */
  TEST_ASSERT_EQ(k_ra8_ok,
                 ra8_dfu_enc_key_record_seal(k_t_key_id_otp,
                                             k_ra8_dfu_enc_flag_ecies_p256,
                                             k_valid_scalar_otp,
                                             k_fp_otp,
                                             &rec));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_dfu_enc_key_record_validate(&rec));

  /* Bad magic / version / CRC. */
  ra8_dfu_enc_key_record_t bad = rec;
  bad.magic                    = (uint32_t)k_t_bad_magic;
  TEST_ASSERT_EQ(k_ra8_err_validation_failed, ra8_dfu_enc_key_record_validate(&bad));

  bad         = rec;
  bad.version = (uint32_t)k_t_bad_version;
  TEST_ASSERT_EQ(k_ra8_err_validation_failed, ra8_dfu_enc_key_record_validate(&bad));

  bad = rec;
  bad.priv_scalar[k_t_scalar_first_idx] ^= (uint8_t)k_t_byte_one;
  TEST_ASSERT_EQ(k_ra8_err_crc_mismatch, ra8_dfu_enc_key_record_validate(&bad));

  ra8_dfu_enc_key_record_zeroize(&rec);
  ra8_dfu_enc_key_record_zeroize(&bad);

  TEST_END("ra8_dfu_enc_key: record seal + validation (MC/DC)");
}

/**
 * @brief Default provider OTP provision, read-back, overwrite refusal, and zeroize.
 */
static void test_default_provider_otp_roundtrip(void)
{
  TEST_BEGIN("ra8_dfu_enc_key: default provider OTP provision + read + zeroize");

  ra8_dfu_enc_key_reset_host_otp();
  const ra8_dfu_enc_key_provider_t* prov = ra8_dfu_enc_key_default_provider();
  TEST_ASSERT(prov != nullptr);
  TEST_ASSERT_EQ((uint8_t)k_t_allow_dev_no, prov->allow_dev);
  TEST_ASSERT(prov->read_dev == nullptr);

  /* Virgin OTP slot returns k_ra8_err_not_found and leaves out_slot untouched. */
  ra8_dfu_enc_key_slot_t slot = {};
  fill_bytes((uint8_t*)&slot, (uint32_t)sizeof(slot), (uint8_t)k_t_byte_sentinel);
  TEST_ASSERT_EQ(k_ra8_err_not_found, ra8_dfu_enc_key_load(prov, k_t_slot_id, &slot));
  TEST_ASSERT(
    all_bytes_eq((const uint8_t*)&slot, (uint32_t)sizeof(slot), (uint8_t)k_t_byte_sentinel));

  /* Provisioning NULL or invalid record fails closed. */
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, ra8_dfu_enc_key_provision_otp(nullptr));
  ra8_dfu_enc_key_record_t blank_rec = {};
  TEST_ASSERT_EQ(k_ra8_err_validation_failed, ra8_dfu_enc_key_provision_otp(&blank_rec));

  /* Seal + provision valid OTP record. */
  ra8_dfu_enc_key_record_t rec = {};
  TEST_ASSERT_EQ(k_ra8_ok,
                 ra8_dfu_enc_key_record_seal(k_t_key_id_otp,
                                             k_ra8_dfu_enc_flag_ecies_p256,
                                             k_valid_scalar_otp,
                                             k_fp_otp,
                                             &rec));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_dfu_enc_key_provision_otp(&rec));

  /* Second provision must refuse silent overwrite with k_ra8_err_exists. */
  TEST_ASSERT_EQ(k_ra8_err_exists, ra8_dfu_enc_key_provision_otp(&rec));

  /* Load from default provider returns the OTP key. */
  TEST_ASSERT_EQ(k_ra8_ok, ra8_dfu_enc_key_load(prov, k_t_slot_id, &slot));
  TEST_ASSERT_EQ((uint8_t)k_ra8_dfu_enc_backend_otp, slot.backend);
  TEST_ASSERT_EQ((uint32_t)k_t_key_id_otp, slot.key_id);
  TEST_ASSERT_EQ((uint32_t)k_ra8_dfu_enc_flag_ecies_p256, slot.flags);
  TEST_ASSERT(
    bytes_eq(slot.priv_scalar, k_valid_scalar_otp, (uint32_t)k_ra8_dfu_enc_privkey_bytes));
  TEST_ASSERT(bytes_eq(slot.pub_fingerprint, k_fp_otp, (uint32_t)k_ra8_dfu_enc_fingerprint_bytes));

  /* Zeroize scrubs every byte of slot and record; NULL is a safe no-op. */
  ra8_dfu_enc_key_zeroize(nullptr);
  ra8_dfu_enc_key_record_zeroize(nullptr);
  ra8_dfu_enc_key_zeroize(&slot);
  ra8_dfu_enc_key_record_zeroize(&rec);
  TEST_ASSERT(all_bytes_eq((const uint8_t*)&slot, (uint32_t)sizeof(slot), (uint8_t)k_t_byte_zero));
  TEST_ASSERT(all_bytes_eq((const uint8_t*)&rec, (uint32_t)sizeof(rec), (uint8_t)k_t_byte_zero));

  ra8_dfu_enc_key_reset_host_otp();
  TEST_END("ra8_dfu_enc_key: default provider OTP provision + read + zeroize");
}

/**
 * @brief Three-tier resolution order, RSIP precedence, and fail-closed corruption (MC/DC).
 *
 * @par MC/DC:
 * Covers:
 * - RSIP present -> wins over OTP and dev;
 * - RSIP hardware error -> fail-closed (no fallback to OTP/dev);
 * - RSIP unavailable + OTP valid -> OTP wins over dev;
 * - RSIP unavailable + OTP corrupt CRC -> fail-closed (NEVER falls back to dev);
 * - RSIP unavailable + OTP blank + allow_dev=0 -> denied (k_ra8_err_not_found);
 * - RSIP unavailable + OTP blank + allow_dev=1 -> dev fallback loads;
 * - OTP record carrying k_ra8_dfu_enc_flag_dev_only with allow_dev=0 -> k_ra8_err_access_denied.
 */
static void test_provider_hierarchy_and_fail_closed_mcdc(void)
{
  TEST_BEGIN("ra8_dfu_enc_key: provider hierarchy + fail-closed (MC/DC)");

  ra8_dfu_enc_key_slot_t slot = {};
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, ra8_dfu_enc_key_load(nullptr, k_t_slot_id, &slot));

  ra8_dfu_enc_key_provider_t prov = {
    .read_rsip = mock_read_rsip,
    .read_otp  = mock_read_otp,
    .read_dev  = mock_read_dev,
    .allow_dev = (uint8_t)k_t_allow_dev_yes,
  };
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, ra8_dfu_enc_key_load(&prov, k_t_slot_id, nullptr));

  /* Invalid allow_dev > 1 rejected. */
  prov.allow_dev = (uint8_t)k_t_allow_dev_bogus;
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg, ra8_dfu_enc_key_load(&prov, k_t_slot_id, &slot));
  prov.allow_dev = (uint8_t)k_t_allow_dev_yes;

  /* Prepare valid OTP and dev records. */
  TEST_ASSERT_EQ(k_ra8_ok,
                 ra8_dfu_enc_key_record_seal(k_t_key_id_otp,
                                             k_ra8_dfu_enc_flag_ecies_p256,
                                             k_valid_scalar_otp,
                                             k_fp_otp,
                                             &s_mock_otp_rec));
  TEST_ASSERT_EQ(
    k_ra8_ok,
    ra8_dfu_enc_key_record_seal(k_t_key_id_dev,
                                k_ra8_dfu_enc_flag_ecies_p256 | k_ra8_dfu_enc_flag_dev_only,
                                k_valid_scalar_dev,
                                k_fp_dev,
                                &s_mock_dev_rec));

  /* 1. RSIP slot wins over OTP and dev when available. */
  s_mock_rsip_slot = (ra8_dfu_enc_key_slot_t){
    .backend = (uint8_t)k_ra8_dfu_enc_backend_rsip_slot,
    .key_id  = (uint32_t)k_t_key_id_rsip,
    .flags   = (uint32_t)k_ra8_dfu_enc_flag_ecies_p256,
  };
  s_mock_rsip_err = k_ra8_ok;
  s_mock_otp_err  = k_ra8_ok;
  s_mock_dev_err  = k_ra8_ok;
  TEST_ASSERT_EQ(k_ra8_ok, ra8_dfu_enc_key_load(&prov, k_t_slot_id, &slot));
  TEST_ASSERT_EQ((uint8_t)k_ra8_dfu_enc_backend_rsip_slot, slot.backend);
  TEST_ASSERT_EQ((uint32_t)k_t_key_id_rsip, slot.key_id);
  ra8_dfu_enc_key_zeroize(&slot);

  /* 2. RSIP hardware fault fails closed (does NOT fall back to OTP or dev). */
  s_mock_rsip_err = k_ra8_err_hw_error;
  TEST_ASSERT_EQ(k_ra8_err_hw_error, ra8_dfu_enc_key_load(&prov, k_t_slot_id, &slot));

  /* 3. RSIP not_supported -> OTP wins over dev. */
  s_mock_rsip_err = k_ra8_err_not_supported;
  TEST_ASSERT_EQ(k_ra8_ok, ra8_dfu_enc_key_load(&prov, k_t_slot_id, &slot));
  TEST_ASSERT_EQ((uint8_t)k_ra8_dfu_enc_backend_otp, slot.backend);
  TEST_ASSERT_EQ((uint32_t)k_t_key_id_otp, slot.key_id);
  ra8_dfu_enc_key_zeroize(&slot);

  /* 4. Corrupt OTP record fails closed and NEVER falls back to dev key. */
  s_mock_otp_rec.priv_scalar[k_t_scalar_first_idx] ^= (uint8_t)k_t_byte_one;
  TEST_ASSERT_EQ(k_ra8_err_crc_mismatch, ra8_dfu_enc_key_load(&prov, k_t_slot_id, &slot));
  s_mock_otp_rec.priv_scalar[k_t_scalar_first_idx] ^= (uint8_t)k_t_byte_one;

  /* 5. OTP dev_only record denied when allow_dev == 0. */
  TEST_ASSERT_EQ(
    k_ra8_ok,
    ra8_dfu_enc_key_record_seal(k_t_key_id_otp,
                                k_ra8_dfu_enc_flag_ecies_p256 | k_ra8_dfu_enc_flag_dev_only,
                                k_valid_scalar_otp,
                                k_fp_otp,
                                &s_mock_otp_rec));
  prov.allow_dev = (uint8_t)k_t_allow_dev_no;
  TEST_ASSERT_EQ(k_ra8_err_access_denied, ra8_dfu_enc_key_load(&prov, k_t_slot_id, &slot));

  /* 6. Blank OTP + allow_dev == 0 -> k_ra8_err_not_found (dev key ignored). */
  fill_bytes((uint8_t*)&s_mock_otp_rec, (uint32_t)sizeof(s_mock_otp_rec), (uint8_t)k_t_byte_erased);
  TEST_ASSERT_EQ(k_ra8_err_not_found, ra8_dfu_enc_key_load(&prov, k_t_slot_id, &slot));

  /* 7. Blank OTP + allow_dev == 1 -> dev fallback succeeds. */
  prov.allow_dev = (uint8_t)k_t_allow_dev_yes;
  TEST_ASSERT_EQ(k_ra8_ok, ra8_dfu_enc_key_load(&prov, k_t_slot_id, &slot));
  TEST_ASSERT_EQ((uint8_t)k_ra8_dfu_enc_backend_dev_key, slot.backend);
  TEST_ASSERT_EQ((uint32_t)k_t_key_id_dev, slot.key_id);
  TEST_ASSERT(
    bytes_eq(slot.priv_scalar, k_valid_scalar_dev, (uint32_t)k_ra8_dfu_enc_privkey_bytes));

  ra8_dfu_enc_key_zeroize(&slot);
  ra8_dfu_enc_key_record_zeroize(&s_mock_otp_rec);
  ra8_dfu_enc_key_record_zeroize(&s_mock_dev_rec);

  TEST_END("ra8_dfu_enc_key: provider hierarchy + fail-closed (MC/DC)");
}

int main(void)
{
  test_scalar_validation_mcdc();
  test_record_seal_and_validate_mcdc();
  test_default_provider_otp_roundtrip();
  test_provider_hierarchy_and_fail_closed_mcdc();
  return 0;
}
