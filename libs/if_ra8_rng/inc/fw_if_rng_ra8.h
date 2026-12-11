/**
 * @file fw_if_rng_ra8.h
 * @brief RA8 RSIP-E50D TRNG chip adapter for the neutral `fw_if_rng` port.
 * @ingroup grp_fw_rng
 *
 * @par Tag
 * [Ring 3 / HAL] {World: S}
 *
 * @details
 * Fills the two `fw_rng_iface_t` ops over `ra8_hal`'s RSIP TRNG seam
 * (`ra8_rsip_get_backend(k_ra8_rsip_op_trng)` and `ra8_rsip_trng_read`).
 *
 * @par Fail-closed RSIP hardware contract
 * The RA8D2 Hardware User's Manual (Ch 52, RSIP-E50D) does not publish a
 * direct register map for the TRNG; silicon access requires the procedural
 * RSIP primitive layer. Until that procedural TRNG backend is integrated,
 * `ra8_rsip_get_backend(k_ra8_rsip_op_trng)` returns
 * `k_ra8_rsip_backend_unsupported` and `ra8_rsip_trng_read` fails closed with
 * ::k_ra8_err_not_supported.
 *
 * This adapter honours that contract strictly:
 *   - `ready` reports `true` only when `ra8_rsip_get_backend` reports
 *     `k_ra8_rsip_backend_hardware`, and `false` otherwise;
 *   - `fill` refuses requests with ::k_ra8_err_not_supported (leaving the
 *     caller's buffer untouched) whenever the hardware TRNG backend is absent,
 *     and NEVER substitutes a deterministic or software PRNG for key-grade
 *     entropy;
 *   - when a real hardware TRNG backend is active, `fill` supports arbitrary
 *     byte lengths by draining 32-bit TRNG words and staging any trailing
 *     1..3 bytes in a stack word that is scrubbed before return.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */

#pragma once

#ifdef __cplusplus
extern "C" {
#endif

#include "fw_if_rng.h"
#include "ra8_err.h"

/**
 * @brief The ops struct this adapter fills.
 *
 * @details
 * Static storage with no context: the RA8 RSIP engine is a chip singleton, so
 * ::fw_rng_bind is called with a NULL `ctx` and the ops ignore it.
 *
 * @return Borrowed ops struct, never NULL.
 * @since 0.1.0
 */
const fw_rng_iface_t* fw_rng_ra8_iface(void);

/**
 * @brief Bind a handle to this chip adapter.
 *
 * @details
 * Convenience over `fw_rng_bind(rng, fw_rng_ra8_iface(), nullptr)`.
 *
 * @param[out] rng Caller-owned handle, contents ignored on entry.
 * @return As ::fw_rng_bind.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t fw_rng_ra8_bind(fw_rng_t* rng);

#ifdef __cplusplus
}
#endif
