/**
 * @file ra8_dfu_decrypt.h
 * @brief Decrypt-on-copy engine for encrypted DFU slot images (ECIES-P256 + AES-128-CTR).
 * @ingroup grp_security
 *
 * @par Tag
 * [Ring 4 / Service] {World: S}
 *
 * @details
 * Implements the Secure-world bootloader decryption pipeline documented in
 * ``docs/ENCRYPTED_DFU_BOOTLOADER.md`` while remaining 100% compatible with
 * unencrypted plaintext-signed images:
 *
 *  - **Plaintext signed image:**
 *    ``[ plaintext_body (body_len B) ] [ ROT1 trailer (116 B) ]``
 *  - **Encrypted signed image:**
 *    ``[ ciphertext_body (body_len B) ] [ R8EN envelope (148 B) ] [ ROT1 trailer (116 B) ]``
 *
 * ## Security invariants
 *
 *  - **Ciphertext at rest:** the MRAM slot is read-only and never modified;
 *    plaintext is decrypted strictly into the SRAM copy-to-run window
 *    (::k_ra8_dfu_run_base) and never lands in MRAM.
 *  - **Authenticate envelope before decrypt:** ``R8EN`` structural fields and
 *    the ``HMAC-SHA256(K_mac, envelope[0..116))`` tag are verified in constant
 *    time BEFORE unwrapping ``K_img`` or decrypting any payload bytes, so a
 *    wrong device key or tampered envelope fails fast.
 *  - **Verify plaintext signature before launch:** after decrypting into SRAM,
 *    ::ra8_rot_verify_image authenticates the decrypted plaintext against the
 *    trailing ``ROT1`` ECDSA-P256 signature.
 *  - **Fail-closed SRAM scrub and key zeroization:** every transient secret
 *    (``d_dev``, ECDH shared secret ``Z``, ``K_enc``, ``K_mac``, ``K_img``) is
 *    scrubbed via volatile stores immediately after use, and ANY failure
 *    zeroizes the entire SRAM destination buffer before returning.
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

#include "ra8_dfu_enc_key.h"
#include "ra8_err.h"
#include "ra8_rot.h"

/**
 * @enum ra8_dfu_enc_size_t
 * @brief Fixed byte lengths for the 148-byte ``R8EN`` envelope and ECIES primitives.
 *
 * @details
 * Mirrors the canonical wire layout in ``docs/ENCRYPTED_DFU_BOOTLOADER.md`` and
 * ``scripts/secrets/dfu_image_encrypt.py``. The total envelope size is 148 bytes
 * (37 x 4 bytes), keeping the trailing ``ROT1`` structure strictly 4-byte aligned.
 *
 * @invariant ``k_ra8_dfu_enc_envelope_mac_span + k_ra8_dfu_enc_mac_tag_bytes ==
 *            k_ra8_dfu_enc_envelope_bytes``.
 * @invariant ``k_ra8_dfu_enc_nonce_random_bytes + k_ra8_dfu_enc_nonce_counter_bytes ==
 *            k_ra8_dfu_enc_nonce_iv_bytes``.
 *
 * @since 0.1.0
 */
typedef enum : uint8_t {
  k_ra8_dfu_enc_reserved_bytes      = 3U,   /**< Explicit zero alignment padding bytes.     */
  k_ra8_dfu_enc_nonce_counter_bytes = 4U,   /**< Trailing 32-bit big-endian CTR counter.    */
  k_ra8_dfu_enc_nonce_random_bytes  = 12U,  /**< Random 96-bit per-image CTR nonce prefix.  */
  k_ra8_dfu_enc_aes_key_bytes       = 16U,  /**< AES-128 content/wrap key length.           */
  k_ra8_dfu_enc_nonce_iv_bytes      = 16U,  /**< Initial 16-byte AES-128-CTR counter block. */
  k_ra8_dfu_enc_shared_secret_bytes = 32U,  /**< P-256 ECDH shared secret Z (BE X-coord).   */
  k_ra8_dfu_enc_mac_key_bytes       = 32U,  /**< HKDF-derived HMAC-SHA256 key length.       */
  k_ra8_dfu_enc_mac_tag_bytes       = 32U,  /**< Envelope HMAC-SHA256 authentication tag.   */
  k_ra8_dfu_enc_envelope_mac_span   = 116U, /**< Leading envelope bytes covered by mac_tag. */
  k_ra8_dfu_enc_envelope_bytes      = 148U, /**< Total binary length of an R8EN envelope.   */
} ra8_dfu_enc_size_t;

static_assert(sizeof(ra8_dfu_enc_size_t) == 1U, "ABI enum width");

/**
 * @enum ra8_dfu_enc_const_t
 * @brief ``R8EN`` envelope magic, schema version, and algorithm flags.
 *
 * @details
 * Every valid ``R8EN`` envelope sets ``magic == k_ra8_dfu_enc_envelope_magic``,
 * ``version == k_ra8_dfu_enc_envelope_version``, and
 * ``flags == k_ra8_dfu_enc_envelope_flag_ecies_aes128_ctr`` with zero unknown bits.
 *
 * @since 0.1.0
 */
typedef enum : uint32_t {
  /** ASCII "R8EN" envelope marker. */
  k_ra8_dfu_enc_envelope_magic = 0x5238454EU,
  /** Envelope schema version 1. */
  k_ra8_dfu_enc_envelope_version = 0x00000001U,
  /** ECIES-P256 + AES-128-CTR algorithm bit. */
  k_ra8_dfu_enc_envelope_flag_ecies_aes128_ctr = 0x00000001U,
  /** Recognized envelope flag bitmask. */
  k_ra8_dfu_enc_envelope_flag_valid_mask = 0x00000001U,
} ra8_dfu_enc_const_t;

static_assert(sizeof(ra8_dfu_enc_const_t) == 4U, "ABI enum width");

/**
 * @enum ra8_dfu_enc_image_kind_t
 * @brief Classification of the trailer immediately following a staged image body.
 *
 * @details
 * Determined by inspecting the 4-byte little-endian magic at
 * ``slot_base + body_len``: ``"ROT1"`` identifies an unencrypted plaintext
 * signed image, ``"R8EN"`` identifies an encrypted signed image whose ``ROT1``
 * trailer follows 148 bytes later, and any other value is unknown (denied).
 *
 * @since 0.1.0
 */
typedef enum : uint8_t {
  k_ra8_dfu_img_kind_unknown   = 0U, /**< Unrecognized or missing trailer magic. */
  k_ra8_dfu_img_kind_plaintext = 1U, /**< Plaintext signed image ([body][ROT1]). */
  k_ra8_dfu_img_kind_encrypted = 2U, /**< Encrypted image ([ct][R8EN][ROT1]).    */
} ra8_dfu_enc_image_kind_t;

static_assert(sizeof(ra8_dfu_enc_image_kind_t) == 1U, "ABI enum width");
static_assert(k_ra8_dfu_img_kind_unknown == 0U, "ABI enum value");
static_assert(k_ra8_dfu_img_kind_plaintext == 1U, "ABI enum value");
static_assert(k_ra8_dfu_img_kind_encrypted == 2U, "ABI enum value");

/**
 * @struct ra8_dfu_enc_envelope_t
 * @brief 148-byte authenticated ECIES-P256 + AES-128-CTR encryption envelope.
 *
 * @details
 * Placed contiguously at ``slot_base + body_len`` between the ciphertext body
 * and the plaintext-signed ``ROT1`` trailer. All multi-byte integers are
 * little-endian and all fields are naturally aligned with zero implicit padding.
 *
 * @invariant ``sizeof(ra8_dfu_enc_envelope_t) == 148``.
 * @invariant ``reserved[0..2] == {0, 0, 0}``.
 * @invariant ``nonce_iv[12..15] == {0, 0, 0, 0}``.
 * @invariant ``mac_tag == HMAC-SHA256(K_mac, bytes[0..116))``.
 *
 * @see ra8_dfu_enc_envelope_validate
 * @see ra8_dfu_decrypt_body_with_key
 * @since 0.1.0
 */
typedef struct {
  /** Envelope magic (must equal ::k_ra8_dfu_enc_envelope_magic, "R8EN"). */
  uint32_t magic;
  /** Envelope schema version (must equal ::k_ra8_dfu_enc_envelope_version). */
  uint32_t version;
  /** Algorithm bitmask (must equal ::k_ra8_dfu_enc_envelope_flag_ecies_aes128_ctr). */
  uint32_t flags;
  /** Encrypted / plaintext body length in bytes (``1 .. k_ra8_rot_body_max``). */
  uint32_t body_len;
  /** Ephemeral NIST P-256 public key Q_e (``0x04 || X(32) || Y(32)``). */
  uint8_t ephem_pubkey[k_ra8_dfu_enc_pubkey_bytes];
  /** Explicit 4-byte alignment padding; must be all zero. */
  uint8_t reserved[k_ra8_dfu_enc_reserved_bytes];
  /** AES-128-CTR initial counter block: 12-byte nonce || 4 zero counter bytes. */
  uint8_t nonce_iv[k_ra8_dfu_enc_nonce_iv_bytes];
  /** Wrapped per-image content key: ``AES-128-CTR(K_enc, 0^16, K_img)``. */
  uint8_t wrapped_key[k_ra8_dfu_enc_aes_key_bytes];
  /** ``HMAC-SHA256(K_mac, envelope_bytes[0..116))`` authentication tag. */
  uint8_t mac_tag[k_ra8_dfu_enc_mac_tag_bytes];
} ra8_dfu_enc_envelope_t;

static_assert(sizeof(ra8_dfu_enc_envelope_t) == 148U, "ABI envelope size");
static_assert(alignof(ra8_dfu_enc_envelope_t) == 4U, "ABI envelope alignment");
static_assert(offsetof(ra8_dfu_enc_envelope_t, magic) == 0U, "ABI magic offset");
static_assert(offsetof(ra8_dfu_enc_envelope_t, version) == 4U, "ABI version offset");
static_assert(offsetof(ra8_dfu_enc_envelope_t, flags) == 8U, "ABI flags offset");
static_assert(offsetof(ra8_dfu_enc_envelope_t, body_len) == 12U, "ABI body_len offset");
static_assert(offsetof(ra8_dfu_enc_envelope_t, ephem_pubkey) == 16U, "ABI ephem_pubkey offset");
static_assert(offsetof(ra8_dfu_enc_envelope_t, reserved) == 81U, "ABI reserved offset");
static_assert(offsetof(ra8_dfu_enc_envelope_t, nonce_iv) == 84U, "ABI nonce_iv offset");
static_assert(offsetof(ra8_dfu_enc_envelope_t, wrapped_key) == 100U, "ABI wrapped_key offset");
static_assert(offsetof(ra8_dfu_enc_envelope_t, mac_tag) == 116U, "ABI mac_tag offset");

/**
 * @typedef ra8_dfu_decrypt_ecdh_fn_t
 * @brief NIST P-256 ECDH shared-secret callback (DI seam).
 *
 * @param[in]  priv_scalar32 32-byte big-endian device scalar d in ``[1, n - 1]``.
 * @param[in]  peer_pubkey65 65-byte uncompressed peer point ``0x04 || X || Y``.
 * @param[out] out_shared32  32-byte big-endian shared secret X-coordinate Z.
 *
 * @return ``ra8_err_t`` outcome.
 * @retval k_ra8_ok                    Valid peer point and non-zero shared secret Z written.
 * @retval k_ra8_err_validation_failed Peer point off-curve or invalid scalar.
 * @retval other                       Underlying crypto engine fault.
 *
 * @since 0.1.0
 */
typedef ra8_err_t (*ra8_dfu_decrypt_ecdh_fn_t)(const uint8_t* priv_scalar32,
                                               const uint8_t* peer_pubkey65,
                                               uint8_t*       out_shared32);

/**
 * @typedef ra8_dfu_decrypt_aes_ctr_fn_t
 * @brief NIST SP 800-38A AES-128-CTR stream cipher callback (DI seam).
 *
 * @param[in]  key16 16-byte AES-128 key.
 * @param[in]  iv16  16-byte initial counter block (big-endian counter increment).
 * @param[in]  in    Input buffer (``len`` readable bytes).
 * @param[out] out   Output buffer (``len`` writable bytes; may alias ``in``).
 * @param[in]  len   Byte length to process.
 *
 * @return ``ra8_err_t`` outcome.
 * @retval k_ra8_ok Output buffer populated with AES-128-CTR keystream XOR input.
 * @retval other    Underlying crypto engine fault.
 *
 * @since 0.1.0
 */
typedef ra8_err_t (*ra8_dfu_decrypt_aes_ctr_fn_t)(const uint8_t* key16,
                                                  const uint8_t* iv16,
                                                  const uint8_t* in,
                                                  uint8_t*       out,
                                                  uint32_t       len);

/**
 * @typedef ra8_dfu_decrypt_sha256_fn_t
 * @brief One-shot SHA-256 hash callback used by HKDF-SHA256 and HMAC-SHA256 (DI seam).
 *
 * @param[in]  data  Input bytes (may be NULL when ``len == 0``).
 * @param[in]  len   Input length in bytes.
 * @param[out] out32 32-byte SHA-256 digest destination.
 *
 * @return ``ra8_err_t`` outcome.
 * @retval k_ra8_ok Digest written to ``out32``.
 * @retval other    Underlying hash engine fault.
 *
 * @since 0.1.0
 */
typedef ra8_err_t (*ra8_dfu_decrypt_sha256_fn_t)(const uint8_t* data, uint32_t len, uint8_t* out32);

/**
 * @struct ra8_dfu_decrypt_crypto_t
 * @brief Dependency-injection vtable supplying ECDH-P256, AES-128-CTR, and SHA-256.
 *
 * @details
 * On freestanding targets, ``dfu_bootloader`` binds this vtable via
 * ::ra8_dfu_decrypt_set_crypto using its trimmed TF-PSA-Crypto ``p256-m`` ECDH
 * and AES-128-CTR drivers plus ``ra8_rsip_sha256``. Under off-target host builds,
 * leaving the vtable unset (``NULL``) automatically selects the built-in real
 * NIST P-256 + AES-128-CTR + SHA-256 engine so host tests verify bit-exact
 * cryptographic interop with ``scripts/secrets/dfu_image_encrypt.py``.
 *
 * @invariant Every callback pointer is non-NULL when registering a custom vtable.
 *
 * @see ra8_dfu_decrypt_set_crypto
 * @since 0.1.0
 */
typedef struct {
  ra8_dfu_decrypt_ecdh_fn_t    ecdh_p256;  /**< NIST P-256 ECDH shared-secret primitive. */
  ra8_dfu_decrypt_aes_ctr_fn_t aes128_ctr; /**< AES-128-CTR stream cipher primitive.     */
  ra8_dfu_decrypt_sha256_fn_t  sha256;     /**< One-shot SHA-256 hash primitive.         */
} ra8_dfu_decrypt_crypto_t;

/**
 * @brief Validate structural fields of a 148-byte ``R8EN`` encryption envelope.
 *
 * @details
 * Checks non-NULL ``env``, magic (``"R8EN"``), version (``1``), exact flags
 * (``k_ra8_dfu_enc_envelope_flag_ecies_aes128_ctr`` with no unknown bits),
 * ``body_len`` in ``[1, k_ra8_rot_body_max]`` matching ``expected_body_len``,
 * uncompressed P-256 prefix ``ephem_pubkey[0] == 0x04``, zero reserved bytes,
 * and zero trailing 32-bit block counter in ``nonce_iv[12..15]``.
 *
 * @param[in] env               Borrowed pointer to 148-byte envelope; non-NULL.
 * @param[in] expected_body_len Body length recorded in the DFU slot header.
 *
 * @return ``ra8_err_t`` outcome.
 * @retval k_ra8_ok                    Envelope passed all structural checks.
 * @retval k_ra8_err_null_ptr          ``env`` is NULL.
 * @retval k_ra8_err_invalid_size      ``expected_body_len`` out of range or mismatch.
 * @retval k_ra8_err_validation_failed Bad magic, version, flags, prefix, reserved, or IV counter.
 *
 * @pre ``env`` addresses a readable ::ra8_dfu_enc_envelope_t.
 * @pre ``expected_body_len`` is the candidate image body length in bytes.
 * @post No state is mutated; ``env`` is read-only.
 * @post Does not perform curve point validation or MAC verification (those run in decrypt).
 *
 * @note Thread-safe (pure). Calling context: task-safe-reentrant.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t ra8_dfu_enc_envelope_validate(const ra8_dfu_enc_envelope_t* env,
                                                      uint32_t expected_body_len);

/**
 * @brief Classify a staged slot image as plaintext (``ROT1``), encrypted (``R8EN``), or unknown.
 *
 * @details
 * Inspects the 4-byte little-endian magic word at ``slot_base + body_len``
 * without assuming 4-byte pointer alignment on ``body_len``.
 *
 * @param[in] slot_base Base of the staged image body; may be NULL.
 * @param[in] body_len  Image body length in bytes; ``(0, k_ra8_rot_body_max]``.
 *
 * @return ::ra8_dfu_enc_image_kind_t classification.
 * @retval k_ra8_dfu_img_kind_plaintext Magic at ``slot_base + body_len`` is ``"ROT1"``.
 * @retval k_ra8_dfu_img_kind_encrypted Magic at ``slot_base + body_len`` is ``"R8EN"``.
 * @retval k_ra8_dfu_img_kind_unknown   NULL base, out-of-range length, or unrecognized magic.
 *
 * @pre When non-NULL and in range, ``slot_base`` addresses at least ``body_len + 4`` bytes.
 * @pre ``body_len`` came from a validated slot header.
 * @post No state is mutated.
 * @post Read-only over ``slot_base``.
 *
 * @note Thread-safe (pure). Calling context: task-safe-reentrant.
 * @since 0.1.0
 */
ra8_dfu_enc_image_kind_t ra8_dfu_enc_classify_image(const void* slot_base, uint32_t body_len);

/**
 * @brief Locate the 148-byte ``R8EN`` envelope immediately following an encrypted body.
 *
 * @param[in] slot_base Base of the encrypted image body; non-NULL.
 * @param[in] body_len  Body length in bytes; ``(0, k_ra8_rot_body_max]``.
 *
 * @return Pointer to ``slot_base + body_len`` as ::ra8_dfu_enc_envelope_t, or NULL.
 * @retval non-NULL Validated offset pointer when ``slot_base != NULL`` and ``body_len`` in range.
 * @retval nullptr  ``slot_base`` is NULL or ``body_len`` is out of range.
 *
 * @pre ``slot_base`` addresses at least ``body_len + 148`` readable bytes.
 * @pre ``body_len`` is 4-byte aligned (32-byte aligned in DFU slots).
 * @post No state is mutated.
 * @post Returned pointer equals ``(const uint8_t*)slot_base + body_len`` when non-NULL.
 *
 * @note Thread-safe (pure). Calling context: task-safe-reentrant.
 * @since 0.1.0
 */
const ra8_dfu_enc_envelope_t* ra8_dfu_enc_envelope_after(const void* slot_base, uint32_t body_len);

/**
 * @brief Locate the ``ROT1`` authenticity trailer for either a plaintext or encrypted image.
 *
 * @details
 * Classifies ``slot_base + body_len`` via ::ra8_dfu_enc_classify_image:
 *  - for plaintext images (``"ROT1"``), returns ``slot_base + body_len``;
 *  - for encrypted images (``"R8EN"``), returns ``slot_base + body_len + 148``;
 *  - otherwise returns ``nullptr``.
 *
 * @param[in] slot_base Base of the staged image body; non-NULL.
 * @param[in] body_len  Body length in bytes; ``(0, k_ra8_rot_body_max]``.
 *
 * @return Pointer to the ``ROT1`` trailer, or ``nullptr`` on invalid/unknown layout.
 * @retval non-NULL Address of the trailing ::ra8_rot_trailer_t.
 * @retval nullptr  ``slot_base`` is NULL, ``body_len`` out of range, or unknown magic.
 *
 * @pre ``slot_base`` addresses the complete staged image plus trailers.
 * @pre ``body_len`` is 4-byte aligned.
 * @post No state is mutated.
 * @post Read-only over ``slot_base``.
 *
 * @note Thread-safe (pure). Calling context: task-safe-reentrant.
 * @since 0.1.0
 */
const ra8_rot_trailer_t* ra8_dfu_enc_rot_trailer_after(const void* slot_base, uint32_t body_len);

/**
 * @brief Register or clear the crypto primitive vtable used by DFU decryption.
 *
 * @details
 * Passing a non-NULL ``crypto`` validates that all three callbacks
 * (``ecdh_p256``, ``aes128_ctr``, ``sha256``) are non-NULL and installs a copy
 * of the vtable. Passing ``NULL`` clears the registered vtable (reverting to
 * the built-in real host engine off-target, or fail-closed ``not_supported`` on
 * freestanding targets).
 *
 * @param[in] crypto Borrowed crypto vtable to register, or NULL to clear.
 *
 * @return ``ra8_err_t`` outcome.
 * @retval k_ra8_ok           Vtable installed or cleared.
 * @retval k_ra8_err_null_ptr ``crypto`` is non-NULL with one or more NULL callbacks.
 *
 * @pre Called during single-threaded boot initialization (or host test setup).
 * @pre All callback functions remain valid for the lifetime of decryption calls.
 * @post Subsequent decrypt calls dispatch through the registered callbacks.
 * @post On error, previously registered callbacks remain unchanged.
 *
 * @note Not thread-safe; single-threaded boot init only.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t ra8_dfu_decrypt_set_crypto(const ra8_dfu_decrypt_crypto_t* crypto);

/**
 * @brief Register or clear the default key-storage provider used by DFU decryption.
 *
 * @details
 * Overrides the key-storage provider consulted by ::ra8_dfu_decrypt_copy_and_verify
 * (and ::ra8_dfu_launch) when their explicit ``key_provider`` parameter is NULL.
 * Passing NULL restores the immutable production default returned by
 * ::ra8_dfu_enc_key_default_provider (``allow_dev == 0``, RSIP -> Extra-MRAM OTP).
 * Used strictly by opt-in development and bench verification builds to supply a
 * non-OTP development key provider without modifying production defaults.
 *
 * @param[in] provider Borrowed static-lifetime provider to register, or NULL to clear.
 *
 * @return ``ra8_err_t`` outcome.
 * @retval k_ra8_ok Provider override installed or cleared.
 *
 * @pre Called during single-threaded boot initialization (or host test setup).
 * @pre When non-NULL, ``*provider`` remains valid for all subsequent decrypt calls.
 * @post Subsequent decrypt calls with ``key_provider == NULL`` consult ``provider``
 *       (or ::ra8_dfu_enc_key_default_provider when ``provider == NULL``).
 * @post ::ra8_dfu_enc_key_default_provider itself remains immutable.
 *
 * @note Not thread-safe; single-threaded boot init only.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t
ra8_dfu_decrypt_set_key_provider(const ra8_dfu_enc_key_provider_t* provider);

/**
 * @brief Authenticate an ``R8EN`` envelope and decrypt ciphertext into ``out_plaintext``.
 *
 * @details
 * Executes the exact ECIES-P256 + HKDF-SHA256 + AES-128-CTR decryption pipeline:
 *  1. Validates pointer arguments, non-overlapping ``ciphertext``/``out_plaintext``,
 *     ``device_priv_scalar32`` in ``[1, n - 1]``, and ``envelope`` structure.
 *  2. Computes ``Z = ECDH-P256(device_priv_scalar32, envelope->ephem_pubkey)``
 *     (which validates ``ephem_pubkey`` is a point on NIST P-256).
 *  3. Derives ``K_enc (16 B) || K_mac (32 B) = HKDF-SHA256("", Z, "ra8-dfu-ecies-p256-v1", 48)``.
 *  4. Verifies ``HMAC-SHA256(K_mac, envelope[0..116)) == envelope->mac_tag`` in
 *     constant time; a wrong key or tampered envelope fails fast BEFORE
 *     unwrapping ``K_img`` or calling AES-128-CTR.
 *  5. Unwraps ``K_img = AES-128-CTR(K_enc, 0^16, envelope->wrapped_key)``.
 *  6. Decrypts ``ciphertext[0..body_len)`` directly into ``out_plaintext[0..body_len)``
 *     using ``AES-128-CTR(K_img, envelope->nonce_iv)``.
 *  7. Immediately zeroizes ``Z``, ``K_enc``, ``K_mac``, and ``K_img`` via volatile
 *     stores on every exit path; on any error, zeroizes ``out_plaintext[0..body_len)``.
 *
 * @param[in]  ciphertext           Read-only ciphertext body; non-NULL.
 * @param[in]  body_len             Body length in bytes; ``(0, k_ra8_rot_body_max]``.
 * @param[in]  envelope             148-byte ``R8EN`` envelope; non-NULL.
 * @param[in]  device_priv_scalar32 32-byte big-endian device scalar ``d_dev``; non-NULL.
 * @param[out] out_plaintext        Destination SRAM buffer (``body_len`` bytes); non-NULL,
 *                                  strictly disjoint from ``ciphertext``.
 *
 * @return ``ra8_err_t`` outcome.
 * @retval k_ra8_ok                    Envelope authenticated and plaintext decrypted.
 * @retval k_ra8_err_null_ptr          Any pointer parameter is NULL.
 * @retval k_ra8_err_invalid_arg       ``ciphertext`` and ``out_plaintext`` overlap.
 * @retval k_ra8_err_invalid_size      ``body_len`` out of range or disagrees with envelope.
 * @retval k_ra8_err_validation_failed Envelope invalid, bad scalar, or off-curve ``Q_e``.
 * @retval k_ra8_err_checksum_mismatch Envelope HMAC-SHA256 mismatch (wrong key or tamper).
 * @retval k_ra8_err_not_supported     No crypto backend registered on target.
 * @retval other                       Propagated crypto backend fault.
 *
 * @pre ``ciphertext`` and ``out_plaintext`` do not overlap.
 * @pre ``out_plaintext`` addresses at least ``body_len`` writable bytes.
 * @post All derived secrets are scrubbed before return.
 * @post On any error, ``out_plaintext[0..body_len)`` is zeroized and ``ciphertext`` is untouched.
 *
 * @note Not thread-safe; single-threaded Secure boot path.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t ra8_dfu_decrypt_body_with_key(const uint8_t*                ciphertext,
                                                      uint32_t                      body_len,
                                                      const ra8_dfu_enc_envelope_t* envelope,
                                                      const uint8_t* device_priv_scalar32,
                                                      uint8_t*       out_plaintext);

/**
 * @brief Copy or decrypt-on-copy a staged slot image to SRAM and verify its ``ROT1`` signature.
 *
 * @details
 * Unified bootloader staging-to-SRAM gate supporting both legacy plaintext
 * signed images (``[body][ROT1]``) and encrypted signed images
 * (``[ciphertext][R8EN][ROT1]``):
 *
 *  - **Plaintext image:** verifies ``ROT1`` via ::ra8_rot_verify_image over
 *    ``slot_base`` first, then copies ``body_len`` bytes into ``run_dst``.
 *  - **Encrypted image:** validates ``R8EN`` structure and screens the trailing
 *    ``ROT1`` header, loads the device key via ::ra8_dfu_enc_key_load (using
 *    ``key_provider`` or ::ra8_dfu_enc_key_default_provider when NULL) with
 *    mandatory zeroization, authenticates ``R8EN`` HMAC-SHA256, decrypts the
 *    ciphertext directly into ``run_dst`` (source slot stays ciphertext at
 *    rest!), and runs ::ra8_rot_verify_image over the decrypted plaintext in
 *    ``run_dst``.
 *
 * **Fail-closed invariant:** on ANY failure (missing/wrong key, bad MAC, bad
 * curve point, tampered ciphertext, bad ``ROT1`` signature, unknown magic),
 * the entire ``run_dst[0..body_len)`` buffer is zeroized via volatile stores
 * before returning.
 *
 * @param[in]  slot_base       Read-only base of staged slot image; non-NULL.
 * @param[in]  body_len        Image body length in bytes; ``(0, k_ra8_rot_body_max]``.
 * @param[out] run_dst         Writable SRAM destination buffer (disjoint from ``slot_base``).
 * @param[in]  run_dst_cap     Capacity of ``run_dst`` in bytes (must be ``>= body_len``).
 * @param[in]  key_provider    Optional key-slot provider (NULL uses default production provider).
 * @param[out] out_img_version Optional output receiving authenticated ``ROT1.img_version``.
 *
 * @return ``ra8_err_t`` outcome.
 * @retval k_ra8_ok                    ``run_dst[0..body_len)`` holds verified plaintext.
 * @retval k_ra8_err_null_ptr          ``slot_base`` or ``run_dst`` is NULL.
 * @retval k_ra8_err_invalid_arg       ``slot_base`` and ``run_dst`` overlap.
 * @retval k_ra8_err_invalid_size      ``body_len`` out of range or ``run_dst_cap < body_len``.
 * @retval k_ra8_err_not_found         Device decryption key unprovisioned.
 * @retval k_ra8_err_validation_failed Malformed ``R8EN``/``ROT1`` or unknown trailer magic.
 * @retval k_ra8_err_checksum_mismatch Envelope HMAC mismatch or plaintext SHA-256 mismatch.
 * @retval k_ra8_err_crc_mismatch      ``ROT1`` ECDSA-P256 signature verification failed.
 * @retval other                       Propagated key-load or crypto fault.
 *
 * @pre ``slot_base`` addresses the complete staged slot image and trailers.
 * @pre ``run_dst`` addresses at least ``run_dst_cap`` writable bytes disjoint from ``slot_base``.
 * @post On ``k_ra8_ok``, ``run_dst[0..body_len)`` holds authenticated plaintext and
 *       ``*out_img_version`` (if non-NULL) holds ``ROT1.img_version``.
 * @post On any error, ``run_dst[0..body_len)`` is zeroized (when valid/disjoint) and
 *       ``slot_base`` is completely unmodified.
 *
 * @note Not thread-safe; single-threaded Secure boot path.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t
ra8_dfu_decrypt_copy_and_verify(const void*                       slot_base,
                                uint32_t                          body_len,
                                uint8_t*                          run_dst,
                                uint32_t                          run_dst_cap,
                                const ra8_dfu_enc_key_provider_t* key_provider,
                                uint32_t*                         out_img_version);

/**
 * @brief Securely zeroize an arbitrary RAM buffer using volatile stores.
 *
 * @details
 * Overwrites ``buf[0..len)`` with zero bytes that the compiler cannot elide as
 * dead stores. Used to scrub the SRAM copy-to-run window on anti-rollback or
 * post-verify abort paths. Passing ``NULL`` or ``len == 0`` is a safe no-op.
 *
 * @param[in,out] buf Buffer to zeroize; may be NULL.
 * @param[in]     len Number of bytes to scrub.
 *
 * @pre ``buf`` is NULL or addresses at least ``len`` writable bytes.
 * @pre Caller will not execute or read sensitive plaintext from ``buf`` after scrubbing.
 * @post Every byte of ``buf[0..len)`` is zero when ``buf != NULL && len > 0``.
 * @post No other memory is modified.
 *
 * @note Thread-safe on distinct buffers. Calling context: task-safe-reentrant.
 * @since 0.1.0
 */
void ra8_dfu_decrypt_zeroize(uint8_t* buf, uint32_t len);

#ifdef __cplusplus
}
#endif
