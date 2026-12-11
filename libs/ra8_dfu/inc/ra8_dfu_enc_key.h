/**
 * @file ra8_dfu_enc_key.h
 * @brief Device image-decryption key provisioning and RSIP key-slot abstraction.
 * @ingroup grp_security
 *
 * @par Tag
 * [Ring 4 / Service] {World: S}
 *
 * @details
 * Defines the Secure-world device image-decryption key contract for encrypted
 * DFU images (AES-128-CTR image body with per-image symmetric key wrapped by
 * ECIES-P256). Callers resolve the device's NIST P-256 decryption key through
 * a bounded provider seam (::ra8_dfu_enc_key_provider_t) with strict priority
 * order and fail-closed error handling:
 *
 *  1. **RSIP key-slot backend** (::k_ra8_dfu_enc_backend_rsip_slot): primary
 *     target seam for hardware-isolated RSIP-E50D wrapped ECC private keys.
 *  2. **Extra-MRAM OTP backend** (::k_ra8_dfu_enc_backend_otp): sealed 64-byte
 *     record (::ra8_dfu_enc_key_record_t) stored at
 *     ::k_ra8_dfu_enc_extra_mram_addr in Secure-only Extra-MRAM, outside both
 *     DFU application slots, outside Non-Secure TrustZone regions, and blocked
 *     from SWD access once DLM enters locked mode (see ``ra8_dlm.h``).
 *  3. **Opt-in development fallback** (::k_ra8_dfu_enc_backend_dev_key):
 *     permitted ONLY when the provider explicitly sets ``allow_dev == 1`` and
 *     supplies a dev-key reader. Production default providers always set
 *     ``allow_dev = 0`` and ``read_dev = NULL``.
 *
 * ## Security invariants
 *
 *  - **Fail-closed on corruption:** a tampered, bad-CRC, or out-of-range OTP
 *    or RSIP key NEVER falls back to a development key; only a genuinely
 *    unprovisioned slot (``k_ra8_err_not_found``) or an unavailable RSIP
 *    hardware engine (``k_ra8_err_not_supported``) advances to the next tier.
 *  - **Strict curve-order validation:** every loaded P-256 private scalar is
 *    checked for ``1 <= d < n`` (rejecting all-zero, all-0xFF, and ``>= n``).
 *  - **Zeroization:** every transient copy of key material inside this library
 *    is scrubbed via volatile writes before return, and callers MUST invoke
 *    ::ra8_dfu_enc_key_zeroize on their ::ra8_dfu_enc_key_slot_t immediately
 *    after key unwrapping finishes.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */

#pragma once

#ifdef __cplusplus
extern "C" {
#endif

#include <stddef.h>
#include <stdint.h>

#include "ra8_attributes.h"
#include "ra8_err.h"

/**
 * @enum ra8_dfu_enc_key_size_t
 * @brief Fixed byte lengths for P-256 decryption keys and OTP storage records.
 *
 * @details
 * NIST P-256 private scalars are 32-byte big-endian integers in ``[1, n - 1]``
 * (SEC1 v2 Sec 2.3.6). Uncompressed P-256 public keys are 65 bytes
 * (``0x04 || X(32) || Y(32)``). The sealed Extra-MRAM record occupies exactly
 * two 32-byte MRAM program pages (64 bytes total), with an IEEE-802.3 CRC32
 * over the leading 60 bytes.
 *
 * @invariant ``k_ra8_dfu_enc_record_bytes == 2 * k_ra8_dfu_enc_page_bytes``.
 * @invariant ``k_ra8_dfu_enc_record_crc_span + sizeof(uint32_t) ==
 *            k_ra8_dfu_enc_record_bytes``.
 *
 * @since 0.1.0
 */
typedef enum : uint8_t {
  k_ra8_dfu_enc_privkey_bytes     = 32U, /**< NIST P-256 private scalar (BE).  */
  k_ra8_dfu_enc_pubkey_bytes      = 65U, /**< Uncompressed P-256 pubkey.       */
  k_ra8_dfu_enc_fingerprint_bytes = 12U, /**< Truncated SHA-256(Q_dev) prefix. */
  k_ra8_dfu_enc_page_bytes        = 32U, /**< Extra-MRAM program page width.   */
  k_ra8_dfu_enc_record_crc_span   = 60U, /**< Record bytes covered by CRC32.   */
  k_ra8_dfu_enc_record_bytes      = 64U, /**< Total sealed OTP record length.  */
} ra8_dfu_enc_key_size_t;

static_assert(sizeof(ra8_dfu_enc_key_size_t) == 1U, "ABI enum width");

/**
 * @enum ra8_dfu_enc_key_const_t
 * @brief Record magic, schema revision, and Extra-MRAM placement constants.
 *
 * @details
 * Placed at offset ``0x00A0`` relative to ``k_ra8_flash_extra_start``
 * (``0x02E07600``), yielding absolute address ``0x02E076A0`` -- the start of
 * the 96-byte General Purpose OTP region (``GPOTP0..GPOTP23``,
 * ``0x02E076A0..0x02E076FF``, HUM Ch 7.2.25 p 297 and Ch 59.7.4.5 Table 59.15
 * p 3593). The 64-byte sealed record occupies ``0x02E076A0..0x02E076DF``
 * (4 x 16-byte units, two 32-byte MRAM program pages), lying strictly inside
 * General Purpose OTP, strictly clear of ``FSBLCTRL0``
 * (``0x02E07600..0x02E0760F``), the measurement report / code certificate area
 * (``0x02E07610..0x02E0769F``), the unmapped hole (``0x02E07700..0x02E176FF``),
 * ``k_ra8_flash_extra_locked_start`` (``0x02E17700``), and ``ARC_SEC``
 * (``0x02F27E00``).
 *
 * @invariant ``k_ra8_dfu_enc_extra_mram_addr == 0x02E07600U +
 *            k_ra8_dfu_enc_extra_mram_offset``.
 *
 * @since 0.1.0
 */
typedef enum : uint32_t {
  k_ra8_dfu_enc_record_magic      = 0x5238444BU, /**< ASCII "R8DK" key record marker. */
  k_ra8_dfu_enc_record_version    = 0x00000001U, /**< Sealed record schema version.   */
  k_ra8_dfu_enc_extra_mram_offset = 0x000000A0U, /**< Byte offset in Extra-MRAM.      */
  k_ra8_dfu_enc_extra_mram_addr   = 0x02E076A0U, /**< Absolute GP-OTP address.        */
} ra8_dfu_enc_key_const_t;

static_assert(sizeof(ra8_dfu_enc_key_const_t) == 4U, "ABI enum width");

/**
 * @enum ra8_dfu_enc_key_backend_t
 * @brief Provenance tag identifying which storage backend supplied a key slot.
 *
 * @since 0.1.0
 */
typedef enum : uint8_t {
  k_ra8_dfu_enc_backend_none      = 0U, /**< Unprovisioned / empty slot.       */
  k_ra8_dfu_enc_backend_rsip_slot = 1U, /**< RSIP hardware key-slot backend.   */
  k_ra8_dfu_enc_backend_otp       = 2U, /**< Extra-MRAM sealed OTP key record. */
  k_ra8_dfu_enc_backend_dev_key   = 3U, /**< Opt-in development fallback key.  */
} ra8_dfu_enc_key_backend_t;

static_assert(sizeof(ra8_dfu_enc_key_backend_t) == 1U, "ABI enum width");
static_assert(k_ra8_dfu_enc_backend_none == 0U, "ABI enum value");
static_assert(k_ra8_dfu_enc_backend_rsip_slot == 1U, "ABI enum value");
static_assert(k_ra8_dfu_enc_backend_otp == 2U, "ABI enum value");
static_assert(k_ra8_dfu_enc_backend_dev_key == 3U, "ABI enum value");

/**
 * @enum ra8_dfu_enc_key_flags_t
 * @brief Capability and policy bitmask stored in a sealed key record.
 *
 * @details
 * Every valid record MUST set ::k_ra8_dfu_enc_flag_ecies_p256 and MUST NOT set
 * unrecognized bits outside ::k_ra8_dfu_enc_flag_valid_mask. Records carrying
 * ::k_ra8_dfu_enc_flag_dev_only are refused unless the provider explicitly
 * permits development keys (``allow_dev == 1``).
 *
 * @since 0.1.0
 */
typedef enum : uint32_t {
  k_ra8_dfu_enc_flag_none       = 0x00000000U, /**< No capability flags set.       */
  k_ra8_dfu_enc_flag_ecies_p256 = 0x00000001U, /**< NIST P-256 ECIES key-wrap key. */
  k_ra8_dfu_enc_flag_dev_only   = 0x80000000U, /**< Bench/dev key; denied in prod. */
  k_ra8_dfu_enc_flag_valid_mask = 0x80000001U, /**< Mask of all recognized flags.  */
} ra8_dfu_enc_key_flags_t;

static_assert(sizeof(ra8_dfu_enc_key_flags_t) == 4U, "ABI enum width");

/**
 * @struct ra8_dfu_enc_key_record_t
 * @brief 64-byte CRC32-sealed Extra-MRAM / OTP device decryption key record.
 *
 * @details
 * Fixed two-page (64-byte) binary layout written by the provisioning tool
 * (``scripts/secrets/dfu_enc_key_provision.py``) and consumed by the bootloader
 * key-slot reader. Every integer field is little-endian; ``priv_scalar`` is the
 * 32-byte big-endian NIST P-256 private scalar ``d``; ``pub_fingerprint`` holds
 * the first 12 bytes of ``SHA-256(0x04 || X || Y)`` for key-identity matching
 * without exposing secret bytes.
 *
 * @invariant ``sizeof(ra8_dfu_enc_key_record_t) == 64``.
 * @invariant ``crc32`` is IEEE-802.3 CRC32 over bytes ``[0..60)``.
 *
 * @see ra8_dfu_enc_key_record_validate
 * @see ra8_dfu_enc_key_record_seal
 * @since 0.1.0
 */
typedef struct {
  /** Record magic (must equal ::k_ra8_dfu_enc_record_magic). */
  uint32_t magic;
  /** Schema revision (must equal ::k_ra8_dfu_enc_record_version). */
  uint32_t version;
  /** Capability and policy bitmask (::ra8_dfu_enc_key_flags_t). */
  uint32_t flags;
  /** Operator key-slot or revision identifier. */
  uint32_t key_id;
  /** Big-endian NIST P-256 private scalar d in [1, n - 1]. */
  uint8_t priv_scalar[k_ra8_dfu_enc_privkey_bytes];
  /** Leading 12 bytes of SHA-256(Q_dev) for key-identity audit. */
  uint8_t pub_fingerprint[k_ra8_dfu_enc_fingerprint_bytes];
  /** IEEE-802.3 CRC32 over preceding 60 bytes. */
  uint32_t crc32;
} ra8_dfu_enc_key_record_t;

static_assert(sizeof(ra8_dfu_enc_key_record_t) == 64U, "ABI record size");
static_assert(alignof(ra8_dfu_enc_key_record_t) == 4U, "ABI record alignment");
static_assert(offsetof(ra8_dfu_enc_key_record_t, magic) == 0U, "ABI magic offset");
static_assert(offsetof(ra8_dfu_enc_key_record_t, version) == 4U, "ABI version offset");
static_assert(offsetof(ra8_dfu_enc_key_record_t, flags) == 8U, "ABI flags offset");
static_assert(offsetof(ra8_dfu_enc_key_record_t, key_id) == 12U, "ABI key_id offset");
static_assert(offsetof(ra8_dfu_enc_key_record_t, priv_scalar) == 16U, "ABI priv_scalar offset");
static_assert(offsetof(ra8_dfu_enc_key_record_t, pub_fingerprint) == 48U,
              "ABI pub_fingerprint offset");
static_assert(offsetof(ra8_dfu_enc_key_record_t, crc32) == 60U, "ABI crc32 offset");

/**
 * @struct ra8_dfu_enc_key_slot_t
 * @brief Transient bootloader key-slot materialization in Secure RAM.
 *
 * @details
 * Populated by ::ra8_dfu_enc_key_load and held on the bootloader stack ONLY
 * for the duration of ECIES-P256 shared-secret derivation. For an RSIP
 * hardware-isolated slot (``backend == k_ra8_dfu_enc_backend_rsip_slot``),
 * ``priv_scalar`` remains zeroed and ``key_id`` identifies the RSIP slot.
 * For OTP or dev-key backends, ``priv_scalar`` carries the validated 32-byte
 * big-endian P-256 scalar. Callers MUST call ::ra8_dfu_enc_key_zeroize on
 * every exit path.
 *
 * @invariant ``sizeof(ra8_dfu_enc_key_slot_t) == 56``.
 * @invariant ``reserved0..reserved2`` are always zero on a valid slot.
 *
 * @see ra8_dfu_enc_key_load
 * @see ra8_dfu_enc_key_zeroize
 * @since 0.1.0
 */
typedef struct {
  /** Key-storage provenance (::ra8_dfu_enc_key_backend_t). */
  uint8_t backend;
  /** Explicit padding byte; always 0. */
  uint8_t reserved0;
  /** Explicit padding byte; always 0. */
  uint8_t reserved1;
  /** Explicit padding byte; always 0. */
  uint8_t reserved2;
  /** Provisioned key-slot or revision identifier. */
  uint32_t key_id;
  /** Provisioned capability flags (::ra8_dfu_enc_key_flags_t). */
  uint32_t flags;
  /** P-256 private scalar (all zero for hardware RSIP slot). */
  uint8_t priv_scalar[k_ra8_dfu_enc_privkey_bytes];
  /** Leading 12 bytes of SHA-256(Q_dev) for key-identity audit. */
  uint8_t pub_fingerprint[k_ra8_dfu_enc_fingerprint_bytes];
} ra8_dfu_enc_key_slot_t;

static_assert(sizeof(ra8_dfu_enc_key_slot_t) == 56U, "ABI slot size");
static_assert(alignof(ra8_dfu_enc_key_slot_t) == 4U, "ABI slot alignment");
static_assert(offsetof(ra8_dfu_enc_key_slot_t, backend) == 0U, "ABI backend offset");
static_assert(offsetof(ra8_dfu_enc_key_slot_t, reserved0) == 1U, "ABI reserved0 offset");
static_assert(offsetof(ra8_dfu_enc_key_slot_t, reserved1) == 2U, "ABI reserved1 offset");
static_assert(offsetof(ra8_dfu_enc_key_slot_t, reserved2) == 3U, "ABI reserved2 offset");
static_assert(offsetof(ra8_dfu_enc_key_slot_t, key_id) == 4U, "ABI key_id offset");
static_assert(offsetof(ra8_dfu_enc_key_slot_t, flags) == 8U, "ABI flags offset");
static_assert(offsetof(ra8_dfu_enc_key_slot_t, priv_scalar) == 12U, "ABI priv_scalar offset");
static_assert(offsetof(ra8_dfu_enc_key_slot_t, pub_fingerprint) == 44U,
              "ABI pub_fingerprint offset");

/**
 * @typedef ra8_dfu_enc_key_read_rsip_fn_t
 * @brief RSIP key-slot backend reader callback (DI seam).
 *
 * @param[in]  slot_id  Logical key-slot index requested by the bootloader.
 * @param[out] out_slot Destination slot populated on ``k_ra8_ok``; non-NULL.
 *
 * @return ``ra8_err_t`` outcome.
 * @retval k_ra8_ok                RSIP slot populated.
 * @retval k_ra8_err_not_supported RSIP hardware key-slot backend unavailable.
 * @retval k_ra8_err_not_found     Requested RSIP slot is unprovisioned.
 * @retval other                   Hardware or integrity fault (fail-closed).
 *
 * @since 0.1.0
 */
typedef ra8_err_t (*ra8_dfu_enc_key_read_rsip_fn_t)(uint32_t                slot_id,
                                                    ra8_dfu_enc_key_slot_t* out_slot);

/**
 * @typedef ra8_dfu_enc_key_read_otp_fn_t
 * @brief Extra-MRAM / OTP sealed key-record reader callback (DI seam).
 *
 * @param[out] out_record Destination 64-byte record buffer; non-NULL.
 *
 * @return ``ra8_err_t`` outcome.
 * @retval k_ra8_ok            Raw 64-byte record copied into ``*out_record``.
 * @retval k_ra8_err_not_found Storage reports unprovisioned / absent record.
 * @retval other               Bus or storage fault (fail-closed).
 *
 * @since 0.1.0
 */
typedef ra8_err_t (*ra8_dfu_enc_key_read_otp_fn_t)(ra8_dfu_enc_key_record_t* out_record);

/**
 * @typedef ra8_dfu_enc_key_read_dev_fn_t
 * @brief Opt-in development fallback key-record reader callback (DI seam).
 *
 * @param[out] out_record Destination 64-byte record buffer; non-NULL.
 *
 * @return ``ra8_err_t`` outcome.
 * @retval k_ra8_ok            Development key record copied into ``*out_record``.
 * @retval k_ra8_err_not_found No development key configured.
 * @retval other               Fault (fail-closed).
 *
 * @since 0.1.0
 */
typedef ra8_err_t (*ra8_dfu_enc_key_read_dev_fn_t)(ra8_dfu_enc_key_record_t* out_record);

/**
 * @struct ra8_dfu_enc_key_provider_t
 * @brief Dependency-injection vtable for resolving the device decryption key.
 *
 * @details
 * Encapsulates the three-tier key-slot resolution hierarchy (RSIP -> OTP ->
 * opt-in dev fallback). Production builds use ::ra8_dfu_enc_key_default_provider
 * (``allow_dev == 0``, ``read_dev == NULL``); host unit tests inject mock
 * backends to exercise every fallback and fail-closed path deterministically.
 *
 * @invariant ``allow_dev`` is either ``0`` (forbidden) or ``1`` (permitted).
 * @invariant ``reserved0..reserved2`` are zero.
 *
 * @see ra8_dfu_enc_key_load
 * @see ra8_dfu_enc_key_default_provider
 * @since 0.1.0
 */
typedef struct {
  ra8_dfu_enc_key_read_rsip_fn_t read_rsip; /**< Primary: RSIP hardware key slot.  */
  ra8_dfu_enc_key_read_otp_fn_t  read_otp;  /**< Secondary: Extra-MRAM OTP slot.   */
  ra8_dfu_enc_key_read_dev_fn_t  read_dev;  /**< Tertiary: opt-in dev fallback.    */
  uint8_t                        allow_dev; /**< 1 permits dev fallback, 0 denies. */
  uint8_t                        reserved0; /**< Explicit padding; set to 0.       */
  uint8_t                        reserved1; /**< Explicit padding; set to 0.       */
  uint8_t                        reserved2; /**< Explicit padding; set to 0.       */
} ra8_dfu_enc_key_provider_t;

/**
 * @brief Validate a 32-byte big-endian NIST P-256 private scalar ``d``.
 *
 * @details
 * Enforces the SEC1 v2 Sec 2.3.6 private-key domain check ``1 <= d < n`` where
 * ``n = 0xFFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551``
 * is the NIST P-256 group order. Explicitly rejects all-zero, all-0xFF, and
 * any scalar ``>= n``.
 *
 * @param[in] scalar32 Borrowed pointer to 32-byte big-endian scalar; non-NULL.
 *
 * @return ``ra8_err_t`` outcome.
 * @retval k_ra8_ok                    Scalar satisfies ``1 <= d < n``.
 * @retval k_ra8_err_null_ptr          ``scalar32`` is NULL.
 * @retval k_ra8_err_validation_failed Scalar is zero, all-0xFF, or ``>= n``.
 *
 * @pre ``scalar32`` addresses at least 32 readable bytes.
 * @pre Caller holds ``scalar32`` in Secure memory.
 * @post No state is mutated; ``scalar32`` is not modified.
 * @post Execution checks all 32 bytes cleanly without unbounded loops.
 *
 * @note Thread-safe (pure; no shared state). Calling context: task-safe-reentrant.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t ra8_dfu_enc_key_validate_scalar(const uint8_t* scalar32);

/**
 * @brief Validate a 64-byte sealed device decryption key record.
 *
 * @details
 * Screens blank storage (all-0xFF or all-0x00 -> ``k_ra8_err_not_found``),
 * checks ``magic``, ``version``, recognized ``flags`` (requiring
 * ::k_ra8_dfu_enc_flag_ecies_p256), verifies IEEE-802.3 CRC32 over bytes
 * ``[0..60)``, and validates ``priv_scalar`` via
 * ::ra8_dfu_enc_key_validate_scalar.
 *
 * @param[in] record Borrowed pointer to 64-byte record; non-NULL.
 *
 * @return ``ra8_err_t`` outcome.
 * @retval k_ra8_ok                    Record is structurally valid and intact.
 * @retval k_ra8_err_null_ptr          ``record`` is NULL.
 * @retval k_ra8_err_not_found         Record is blank (all-0xFF or all-0x00).
 * @retval k_ra8_err_validation_failed Bad magic, version, flags, or scalar.
 * @retval k_ra8_err_crc_mismatch      Stored CRC32 disagrees with payload.
 *
 * @pre ``record`` addresses a readable ::ra8_dfu_enc_key_record_t.
 * @pre Record bytes are held in Secure memory.
 * @post No state is mutated; ``record`` is not modified.
 * @post Blank storage is distinguished from corrupt storage cleanly.
 *
 * @note Thread-safe (pure; no shared state). Calling context: task-safe-reentrant.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t ra8_dfu_enc_key_record_validate(const ra8_dfu_enc_key_record_t* record);

/**
 * @brief Build and CRC32-seal a ::ra8_dfu_enc_key_record_t from validated inputs.
 *
 * @details
 * Validates ``out_record``, ``priv_scalar32``, ``pub_fingerprint12``, and
 * ``flags`` before writing any output bytes (no-write default on error).
 * Populates magic, version, flags, key_id, scalar, fingerprint, and trailing
 * IEEE-802.3 CRC32.
 *
 * @param[in]  key_id            Operator key identifier / slot index.
 * @param[in]  flags             Bitmask of ::ra8_dfu_enc_key_flags_t.
 * @param[in]  priv_scalar32     Borrowed 32-byte big-endian P-256 scalar; non-NULL.
 * @param[in]  pub_fingerprint12 Borrowed 12-byte SHA-256(Q_dev) prefix; non-NULL.
 * @param[out] out_record        Caller-owned destination record; non-NULL.
 *
 * @return ``ra8_err_t`` outcome.
 * @retval k_ra8_ok                    ``*out_record`` populated and valid.
 * @retval k_ra8_err_null_ptr          Any pointer parameter is NULL.
 * @retval k_ra8_err_validation_failed Flags invalid or P-256 scalar out of range.
 *
 * @pre ``priv_scalar32``, ``pub_fingerprint12``, and ``out_record`` are non-NULL.
 * @pre ``flags`` sets ::k_ra8_dfu_enc_flag_ecies_p256 with no unknown bits.
 * @post On ``k_ra8_ok``, ::ra8_dfu_enc_key_record_validate(out_record) == k_ra8_ok.
 * @post On error, ``*out_record`` is untouched.
 *
 * @note Thread-safe (pure). Calling context: task-safe-reentrant.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t ra8_dfu_enc_key_record_seal(uint32_t                  key_id,
                                                    uint32_t                  flags,
                                                    const uint8_t*            priv_scalar32,
                                                    const uint8_t*            pub_fingerprint12,
                                                    ra8_dfu_enc_key_record_t* out_record);

/**
 * @brief Load the device image-decryption key through the RSIP / OTP / dev hierarchy.
 *
 * @details
 * Resolves the device decryption key in strict priority order:
 *  1. Calls ``provider->read_rsip`` if non-NULL. ``k_ra8_err_not_supported``
 *     or ``k_ra8_err_not_found`` advances to OTP; any other error fails closed.
 *  2. Calls ``provider->read_otp`` if non-NULL and validates the record.
 *     Blank storage (``k_ra8_err_not_found``) advances to dev fallback only if
 *     permitted; any corruption or read fault fails closed without falling back.
 *  3. If ``provider->allow_dev == 1`` and ``provider->read_dev`` is non-NULL,
 *     loads and validates the dev key record.
 *
 * Records marked ::k_ra8_dfu_enc_flag_dev_only are rejected with
 * ``k_ra8_err_access_denied`` whenever ``provider->allow_dev == 0``. All
 * internal temporary copies of key material are zeroized before return.
 *
 * @param[in]  provider Borrowed key-storage provider vtable; non-NULL.
 * @param[in]  slot_id  Logical key-slot index passed to the RSIP backend.
 * @param[out] out_slot Caller-owned slot receiving key material on success; non-NULL.
 *
 * @return ``ra8_err_t`` outcome.
 * @retval k_ra8_ok                    ``*out_slot`` populated with validated key.
 * @retval k_ra8_err_null_ptr          ``provider`` or ``out_slot`` is NULL.
 * @retval k_ra8_err_invalid_arg       ``provider->allow_dev`` is neither 0 nor 1.
 * @retval k_ra8_err_not_found         No backend holds a provisioned key.
 * @retval k_ra8_err_access_denied     Key carries ``dev_only`` while ``allow_dev == 0``.
 * @retval k_ra8_err_crc_mismatch      OTP/dev record CRC failed (fail-closed).
 * @retval k_ra8_err_validation_failed Corrupt record, bad scalar, or invalid RSIP slot.
 * @retval other                       Propagated hardware/storage fault (fail-closed).
 *
 * @pre ``provider`` and ``out_slot`` are non-NULL and reside in Secure memory.
 * @pre ``provider->allow_dev <= 1``.
 * @post On ``k_ra8_ok``, caller MUST call ::ra8_dfu_enc_key_zeroize(out_slot) after use.
 * @post On error, ``*out_slot`` is left untouched (no partial key material published).
 *
 * @note Not thread-safe; invoked on the single-threaded Secure boot path.
 *       Calling context: boot-only / task-only-non-reentrant.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t ra8_dfu_enc_key_load(const ra8_dfu_enc_key_provider_t* provider,
                                             uint32_t                          slot_id,
                                             ra8_dfu_enc_key_slot_t*           out_slot);

/**
 * @brief Securely zeroize a transient ::ra8_dfu_enc_key_slot_t in RAM.
 *
 * @details
 * Overwrites every byte of ``*slot`` with zero using volatile stores that the
 * compiler cannot elide as dead stores. Passing NULL is a safe no-op.
 *
 * @param[in,out] slot Key slot to scrub; may be NULL.
 *
 * @pre ``slot`` is NULL or points to a writable ::ra8_dfu_enc_key_slot_t.
 * @pre Caller will not read key material from ``*slot`` after this call.
 * @post Every byte of ``*slot`` is zero when ``slot != NULL``.
 * @post ``slot->backend == k_ra8_dfu_enc_backend_none`` when ``slot != NULL``.
 *
 * @note Thread-safe on distinct buffers. Calling context: task-safe-reentrant.
 * @since 0.1.0
 */
void ra8_dfu_enc_key_zeroize(ra8_dfu_enc_key_slot_t* slot);

/**
 * @brief Securely zeroize a ::ra8_dfu_enc_key_record_t buffer in RAM.
 *
 * @details
 * Overwrites every byte of ``*record`` with zero using volatile stores that
 * the compiler cannot elide. Passing NULL is a safe no-op.
 *
 * @param[in,out] record Key record buffer to scrub; may be NULL.
 *
 * @pre ``record`` is NULL or points to a writable ::ra8_dfu_enc_key_record_t.
 * @pre Caller will not reuse secret bytes from ``*record`` after this call.
 * @post Every byte of ``*record`` is zero when ``record != NULL``.
 * @post No other state is mutated.
 *
 * @note Thread-safe on distinct buffers. Calling context: task-safe-reentrant.
 * @since 0.1.0
 */
void ra8_dfu_enc_key_record_zeroize(ra8_dfu_enc_key_record_t* record);

/**
 * @brief Return the production default bootloader key-storage provider.
 *
 * @details
 * Wires the fail-closed RSIP hardware key-slot seam and the Secure Extra-MRAM
 * OTP reader at ::k_ra8_dfu_enc_extra_mram_addr (backed by a RAM shadow in
 * off-target host builds), with ``allow_dev = 0`` and ``read_dev = NULL`` so
 * production builds never accept development keys by default.
 *
 * @return Pointer to immutable static-lifetime provider; never NULL.
 * @retval non-NULL Production default ::ra8_dfu_enc_key_provider_t.
 *
 * @pre None; safe to call at any point during Secure boot.
 * @pre Caller does not free or modify the returned struct.
 * @post Returned pointer has ``allow_dev == 0`` and ``read_dev == NULL``.
 * @post No state is mutated.
 *
 * @note Thread-safe (returns immutable static data). Calling context: task-safe-reentrant.
 * @since 0.1.0
 */
const ra8_dfu_enc_key_provider_t* ra8_dfu_enc_key_default_provider(void);

/**
 * @brief Program a validated 64-byte decryption key record into Extra-MRAM OTP.
 *
 * @details
 * Validates ``record`` via ::ra8_dfu_enc_key_record_validate, verifies the
 * target Extra-MRAM slot at ::k_ra8_dfu_enc_extra_mram_addr is currently blank
 * (all-0xFF) so an already-provisioned key is never silently overwritten, and
 * programs both 32-byte pages through ``ra8_flash_extra_mram_write`` (on
 * target) or into the off-target host RAM shadow.
 *
 * @param[in] record Borrowed validated 64-byte record to provision; non-NULL.
 *
 * @return ``ra8_err_t`` outcome.
 * @retval k_ra8_ok                    Both 32-byte OTP pages programmed.
 * @retval k_ra8_err_null_ptr          ``record`` is NULL.
 * @retval k_ra8_err_validation_failed Record failed validation or is blank.
 * @retval k_ra8_err_crc_mismatch      Record CRC32 failed validation.
 * @retval k_ra8_err_exists            OTP slot is already non-blank.
 * @retval other                       Propagated ``ra8_flash_extra_mram_write`` fault.
 *
 * @pre ``record`` passed ::ra8_dfu_enc_key_record_seal or equivalent validation.
 * @pre Target Extra-MRAM slot at ::k_ra8_dfu_enc_extra_mram_addr is blank (0xFF).
 * @post On ``k_ra8_ok``, ::ra8_dfu_enc_key_load against the default provider succeeds.
 * @post On error before write, Extra-MRAM is untouched.
 *
 * @note Not thread-safe; single-threaded factory provisioning only.
 *       Calling context: boot-only / task-only-non-reentrant.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t ra8_dfu_enc_key_provision_otp(const ra8_dfu_enc_key_record_t* record);

/**
 * @brief Reset the host off-target Extra-MRAM OTP shadow back to erased (0xFF).
 *
 * @details
 * Host unit-test helper allowing isolated test cases to reset the in-RAM
 * Extra-MRAM shadow to a virgin (all-0xFF) device state. Compiles to a no-op
 * on freestanding RA8 targets.
 *
 * @par MC/DC:
 * Test-isolation helper for host suites driving ::ra8_dfu_enc_key_default_provider
 * and ::ra8_dfu_enc_key_provision_otp; no production caller invokes this symbol.
 *
 * @pre Called only from host unit tests under ``tests/``.
 * @pre Single-threaded test execution.
 * @post Host OTP shadow reads all-0xFF.
 * @post No effect on freestanding target silicon.
 *
 * @note Test-only helper. Calling context: serialized-test-control.
 * @since 0.1.0
 */
RA8_TEST_HELPER void ra8_dfu_enc_key_reset_host_otp(void);

#ifdef __cplusplus
}
#endif
