/**
 * @file ra8_dfu_antirollback.h
 * @brief DFU anti-rollback (downgrade protection) policy + storage seam.
 * @ingroup grp_security
 *
 * @par Tag
 * [Ring 4 / Service] {World: S}
 *
 * @details
 * Anti-rollback prevents an attacker re-flashing an OLDER but still
 * correctly-signed image -- one that may carry known, since-patched
 * vulnerabilities. It is the second half of the copy-to-run trust gate:
 * ``ra8_rot_verify_image`` (``ra8_rot.h``) proves an image is *authentic*; this
 * module proves the authentic image is not a *downgrade*.
 *
 * ## Policy
 *
 * Each signed image's ``ra8_rot_trailer_t`` carries a monotonic ``img_version``.
 * The device keeps the highest version it has ever accepted in a non-volatile
 * monotonic counter. The launch path:
 *
 *  1. reads the stored minimum version through the injected store;
 *  2. accepts iff ``img_version >= stored_min_version`` (equal is the
 *     re-flash-same-version case and is allowed); and
 *  3. on accept, advances the stored counter to the new version.
 *
 * Any failure -- a null store, a failed read, or (per the default-deny
 * contract) a failed commit -- denies the launch.
 *
 * ## Storage dependency-injection seam
 *
 * The non-volatile counter is reached only through a
 * ::ra8_rot_antirollback_store_t vtable (NASA Rule 9 deviation: function
 * pointers enable Dependency Inversion and host mock injection). Host unit
 * tests inject a mock counter; production uses ::ra8_rot_antirollback_default_store,
 * which reads and monotonically advances the RA8D2 hardware Secure
 * Anti-Rollback Counter (`ARC_SEC` at `0x02F27E00`, 64-bit, values `0..64`,
 * HUM Ch 7.2.22 p 296 and Ch 59.7.4) through `ra8_flash_arc_read()` and
 * `ra8_flash_arc_increment()`.
 *
 * ## Enabling (opt-in, default OFF)
 *
 * Gated behind ``RA8_ENABLE_ROOT_OF_TRUST`` (default OFF), the same flag as the
 * root of trust. Apps that enable the root of trust link the ``ra8_rot``
 * archive; the declarations below reference no external symbol on their own, so
 * a flag-off translation unit gains no link dependency.
 *
 * @note The trailer ``img_version`` IS covered by the image signature: the ECDSA
 *       signature authenticates ``SHA-256`` of the little-endian ``img_version``
 *       concatenated with the body digest, rather than the bare body digest (see
 *       ``ra8_rot_verify_image`` in ``libs/ra8_rot``, matched by the signer
 *       ``scripts/secrets/rot_sign.py``). An attacker holding an older
 *       validly-signed image therefore cannot raise the trailer version to
 *       defeat this check -- the forged version invalidates the signature.
 * @warning On freestanding RA8 targets the default store invokes
 *          ``ra8_flash_arc_read()`` and ``ra8_flash_arc_increment()`` against
 *          ``k_ra8_flash_arc_sec`` (`ARC_SEC` at `0x02F27E00`, capacity 0..64).
 *          Callers MUST initialize the MRAM controller via ``ra8_flash_init()``
 *          before calling ::ra8_rot_antirollback_verify against the default
 *          store, otherwise every read fails closed with
 *          ``k_ra8_err_not_initialized``. Versions above 64 exceed the 64-bit
 *          hardware counter capacity and fail closed with
 *          ``k_ra8_err_out_of_range``.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */

#pragma once

#ifdef __cplusplus
extern "C" {
#endif

#include <stdint.h>

#include "ra8_err.h"

/**
 * @typedef ra8_rot_antirollback_read_fn_t
 * @brief Read the stored highest-accepted image version (DI seam).
 *
 * @details
 * Reads the device's non-volatile monotonic anti-rollback counter -- the
 * highest image version ever accepted. The production implementation reads an
 * OTP / data-flash counter; the host test implementation reads a mock variable.
 * Returning any non-``k_ra8_ok`` code causes the verifier to DEFAULT-DENY.
 *
 * @param[out] out_min_version Receives the stored minimum version; non-NULL.
 *
 * @return ra8_err_t Error code.
 * @retval k_ra8_ok           ``*out_min_version`` holds the stored counter.
 * @retval k_ra8_err_null_ptr ``out_min_version`` is NULL.
 * @retval other             Backing-store read fault (verifier default-denies).
 *
 * @note Thread safety is the implementation's responsibility; the boot-path
 *       caller is single-threaded.
 * @since 0.1.0
 */
typedef ra8_err_t (*ra8_rot_antirollback_read_fn_t)(uint32_t* out_min_version);

/**
 * @typedef ra8_rot_antirollback_commit_fn_t
 * @brief Durably advance the stored highest-accepted image version (DI seam).
 *
 * @details
 * Writes ``new_version`` to the device's non-volatile monotonic anti-rollback
 * counter after an image has been accepted, so future downgrades below this
 * version are rejected. The production implementation programs an OTP /
 * data-flash counter; the host test implementation records a mock variable.
 *
 * @param[in] new_version The just-accepted image version to persist.
 *
 * @return ra8_err_t Error code.
 * @retval k_ra8_ok Counter advanced (or already at/above ``new_version``).
 * @retval other   Backing-store program fault (verifier default-denies).
 *
 * @note Thread safety is the implementation's responsibility; the boot-path
 *       caller is single-threaded.
 * @since 0.1.0
 */
typedef ra8_err_t (*ra8_rot_antirollback_commit_fn_t)(uint32_t new_version);

/**
 * @struct ra8_rot_antirollback_store_t
 * @brief Dependency-injection vtable for the non-volatile version counter.
 *
 * @details
 * The single seam between the pure anti-rollback policy and the durable
 * storage that backs the monotonic counter. Production wires the real OTP /
 * data-flash accessors; host tests wire mocks. Both function pointers must be
 * non-NULL for ::ra8_rot_antirollback_verify to proceed -- a NULL member is a
 * default-deny.
 *
 * @invariant ``read`` and ``commit`` are either both wired to a real backing
 *            or both report "not provisioned" (never one of each).
 *
 * @par Example:
 * @code
 * const ra8_rot_antirollback_store_t* store = ra8_rot_antirollback_default_store();
 * ra8_err_t err = ra8_rot_antirollback_verify(store, image_version);
 * @endcode
 *
 * @see ra8_rot_antirollback_verify
 * @see ra8_rot_antirollback_default_store
 */
typedef struct {
  ra8_rot_antirollback_read_fn_t   read;   /**< Read stored highest-accepted version. */
  ra8_rot_antirollback_commit_fn_t commit; /**< Persist the newly-accepted version.   */
} ra8_rot_antirollback_store_t;

/**
 * @brief Pure downgrade policy: accept iff the image is not older than stored.
 *
 * @details
 * The side-effect-free core of anti-rollback. An image is accepted when its
 * version is greater than or equal to the stored minimum (equal allows a
 * same-version re-flash); a strictly lower version is a downgrade and is
 * rejected. No storage is touched -- callers read the stored minimum first
 * (see ::ra8_rot_antirollback_verify) and default-deny on any read failure
 * before reaching this comparison.
 *
 * @param[in] image_version       Version recorded in the candidate image trailer.
 * @param[in] stored_min_version  Highest version the device has ever accepted.
 *
 * @return ra8_err_t Error code.
 * @retval k_ra8_ok                    ``image_version >= stored_min_version``
 *                                    (newer or equal -- launch permitted).
 * @retval k_ra8_err_validation_failed ``image_version < stored_min_version``
 *                                    (downgrade -- launch refused).
 *
 * @pre ``stored_min_version`` was produced by a successful store read.
 * @pre ``image_version`` came from an already-authenticated image trailer.
 * @post No state is mutated; the result depends only on the inputs.
 * @post On any non-``k_ra8_ok`` return the caller must NOT launch the image.
 *
 * @note Thread-safe (pure; no statics).
 * @see ra8_rot_antirollback_verify
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t ra8_rot_antirollback_check(uint32_t image_version,
                                                   uint32_t stored_min_version);

/**
 * @brief Read the stored minimum, apply the policy, and commit on accept.
 *
 * @details
 * The full anti-rollback gate used by the copy-to-run launch path. Reads the
 * stored highest-accepted version through ``store``, runs
 * ::ra8_rot_antirollback_check, and -- only on accept -- advances the stored
 * counter to ``image_version``. Enforces DEFAULT-DENY: a NULL store, a NULL
 * accessor, a failed read, a downgrade verdict, or a failed commit all return a
 * non-``k_ra8_ok`` code and the caller must NOT launch.
 *
 * @param[in] store         Storage DI vtable; non-NULL with non-NULL members.
 * @param[in] image_version Version from the authenticated image trailer.
 *
 * @return ra8_err_t Error code.
 * @retval k_ra8_ok                    Accepted and the counter was advanced.
 * @retval k_ra8_err_null_ptr          ``store`` (or a member) is NULL.
 * @retval k_ra8_err_validation_failed The image is a downgrade.
 * @retval other                      Store read or commit reported a fault.
 *
 * @pre ``image_version`` belongs to an image that already passed
 *      ``ra8_rot_verify_image`` (authenticity before freshness).
 * @pre The boot path is single-threaded (the store is not re-entrant).
 * @post On ``k_ra8_ok`` the store's persisted version is ``>= image_version``.
 * @post On any non-``k_ra8_ok`` return the caller must NOT launch the image.
 *
 * @note Not thread-safe: mutates the device's non-volatile counter via
 *       ``store->commit``. Call from the single-threaded boot path.
 * @see ra8_rot_antirollback_check
 * @see ra8_rot_antirollback_default_store
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t ra8_rot_antirollback_verify(const ra8_rot_antirollback_store_t* store,
                                                    uint32_t image_version);

/**
 * @brief Read the stored minimum and apply the downgrade policy without committing.
 *
 * @details
 * Trial-boot companion to ::ra8_rot_antirollback_verify. Reads the stored
 * minimum version through ``store->read`` and enforces
 * ::ra8_rot_antirollback_check, but never invokes ``store->commit``. Used when
 * launching an unconfirmed trial slot so a failed trial can still fall back to
 * the previously confirmed version; once confirmed, ::ra8_rot_antirollback_verify
 * advances the monotonic floor. Enforces DEFAULT-DENY on NULL ``store``, NULL
 * ``store->read``, read failure, or a downgrade.
 *
 * @param[in] store         Storage DI vtable; non-NULL with non-NULL ``read``.
 * @param[in] image_version Version from the authenticated image trailer.
 *
 * @return ra8_err_t Error code.
 * @retval k_ra8_ok                    ``image_version >= stored_min``; counter left unchanged.
 * @retval k_ra8_err_null_ptr          ``store`` or ``store->read`` is NULL.
 * @retval k_ra8_err_validation_failed The image is a downgrade.
 * @retval other                       Store read reported a fault.
 *
 * @pre ``image_version`` belongs to an image that already passed ::ra8_rot_verify_image.
 * @post Durable counter is NOT modified.
 * @see ra8_rot_antirollback_verify
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t
ra8_rot_antirollback_verify_no_commit(const ra8_rot_antirollback_store_t* store,
                                      uint32_t                            image_version);

/**
 * @brief Return the hardware `ARC_SEC`-backed default anti-rollback store.
 *
 * @details
 * Returns a process-lifetime store backed by the RA8D2 dedicated 64-bit
 * Secure Anti-Rollback Counter (`ARC_SEC` at `0x02F27E00`, HUM Ch 7.2.22 p 296
 * and Ch 59.7.4). On target, `read` queries `ra8_flash_arc_read(k_ra8_flash_arc_sec)`
 * and `commit` monotonically advances the counter via `ra8_flash_arc_increment()`
 * up to the 64-bit ceiling (`0..64`), failing closed on any HAL error or
 * out-of-range version. On host unit-test builds (`RA8_OFF_TARGET`), an in-RAM
 * 64-step monotonic shadow implements the same contract. The returned pointer
 * has static lifetime; the caller must not free it.
 *
 * @return Pointer to the process-lifetime default store; never NULL.
 * @retval non-NULL The hardware `ARC_SEC`-backed default store.
 *
 * @pre On target, ``ra8_flash_init()`` has been called before using the store.
 * @pre The caller treats any verify failure against this store as DEFAULT-DENY.
 * @post No state is mutated; the same pointer is returned on every call.
 * @post Both ``read`` and ``commit`` pointers in the returned store are non-NULL.
 *
 * @note Thread-safe (returns a pointer to immutable static data).
 * @see ra8_rot_antirollback_verify
 * @since 0.1.0
 */
const ra8_rot_antirollback_store_t* ra8_rot_antirollback_default_store(void);

#ifdef __cplusplus
}
#endif
