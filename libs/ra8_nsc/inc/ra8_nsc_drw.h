/**
 * @file ra8_nsc_drw.h
 * @brief NSC veneers for the Secure-owned 2D Drawing Engine (DRW).
 * @ingroup grp_security
 *
 * @par Tag
 * [Ring 4 / NSC] {World: NSC}
 *
 * @details
 * Exposes CMSE-validated DRW lifecycle and solid-fill primitives to Non-Secure
 * firmware. Because the DRW peripheral resides in the Secure-owned Graphics
 * Power Domain (PDCTRGD / MSTPCRC) and operates as a DMA bus initiator over
 * external SDRAM, the bound framebuffer span and fill descriptors are
 * range-checked with ``RA8_NSC_CHECK_NS_RANGE_R`` / ``_RW`` and bracketed with
 * Secure D-cache maintenance before returning to Non-Secure execution.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */

#pragma once

#ifdef __cplusplus
extern "C" {
#endif

#include <stdint.h>

#include "ra8_drw.h"
#include "ra8_err.h"
#include "ra8_nsc_veneer.h"

/**
 * @brief NSC veneer: power on and bind the DRW engine to a Non-Secure framebuffer.
 *
 * @details
 * Validates that @p cfg and the full Non-Secure framebuffer span
 * ``cfg->pitch_px * height_px * bytes_per_pixel`` are writable from Non-Secure
 * state before delegating to ``ra8_drw_init()``. Records the validated surface
 * geometry so subsequent fill veneers enforce framebuffer bounds and perform
 * matching D-cache maintenance.
 *
 * @param[in] cfg       DRW surface configuration in Non-Secure memory.
 * @param[in] height_px Framebuffer height in pixels (1..4096).
 *
 * @return ``ra8_err_t`` status code.
 * @retval k_ra8_ok                 DRW powered on and bound to the NS surface.
 * @retval k_ra8_err_null_ptr       @p cfg was ``nullptr`` or ``framebuffer_addr`` was 0.
 * @retval k_ra8_err_invalid_arg    @p cfg or framebuffer span failed NS range/bounds checks.
 * @retval k_ra8_err_hw_init_failed Graphics power domain or MSTP bring-up failed.
 *
 * @pre TrustZone SAU/IDAU attribution is active.
 * @pre @p cfg and the target framebuffer lie wholly in Non-Secure RAM/SDRAM.
 * @post On ``k_ra8_ok``, DRW is ready for ::ra8_nsc_drw_fill_rect().
 * @post On error, internal bound state remains inactive.
 *
 * @note Not thread-safe; callers serialize access to the single DRW hardware block.
 * @since 0.1.0
 */
[[nodiscard]] RA8_NSC_VENEER ra8_err_t ra8_nsc_drw_init(const ra8_drw_config_t* cfg,
                                                        uint16_t                height_px);

/**
 * @brief NSC veneer: execute a cache-coherent solid rectangle fill via DRW.
 *
 * @details
 * Range-checks @p rect in Non-Secure memory, validates that the target box
 * lies inside the bound framebuffer, cleans and invalidates CPU D-cache lines
 * over the target rows, runs ``ra8_drw_fill_rect()`` + ``ra8_drw_wait_idle()``,
 * and invalidates the target D-cache lines after DMA completion.
 *
 * @param[in] rect Solid-fill rectangle descriptor in Non-Secure memory.
 *
 * @return ``ra8_err_t`` status code.
 * @retval k_ra8_ok                  Rectangle filled and DRW idle.
 * @retval k_ra8_err_null_ptr        @p rect was ``nullptr``.
 * @retval k_ra8_err_not_initialized ::ra8_nsc_drw_init() has not succeeded.
 * @retval k_ra8_err_invalid_arg     @p rect outside NS RAM or framebuffer bounds.
 * @retval k_ra8_err_hw_timeout      DRW did not return idle within poll budget.
 *
 * @pre ::ra8_nsc_drw_init() completed with ``k_ra8_ok``.
 * @pre @p rect lies in Non-Secure memory and fits inside the bound surface.
 * @post Target pixels in SDRAM match ``rect->color_argb8888``.
 * @post CPU D-cache lines covering @p rect are invalidated for coherent reads.
 *
 * @note Not thread-safe; drives shared DRW registers.
 * @since 0.1.0
 */
[[nodiscard]] RA8_NSC_VENEER ra8_err_t ra8_nsc_drw_fill_rect(const ra8_drw_rect_t* rect);

/**
 * @brief NSC veneer: tear down the DRW engine and release the bound surface.
 *
 * @return ``ra8_err_t`` propagated from ``ra8_drw_deinit()``.
 * @retval k_ra8_ok DRW stopped and NSC state cleared.
 *
 * @pre ::ra8_nsc_drw_init() was called previously.
 * @pre No DRW transfer is in flight.
 * @post Subsequent fill veneers fail closed with ``k_ra8_err_not_initialized``.
 * @post DRW clock gate is released via ``ra8_drw_deinit()``.
 *
 * @note Not thread-safe.
 * @since 0.1.0
 */
[[nodiscard]] RA8_NSC_VENEER ra8_err_t ra8_nsc_drw_deinit(void);

#ifdef __cplusplus
}
#endif
