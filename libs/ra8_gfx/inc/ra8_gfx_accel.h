/**
 * @file ra8_gfx_accel.h
 * @brief Opt-in hardware-acceleration callback seam for ``ra8_gfx``.
 * @ingroup grp_ereader
 *
 * @details
 * Allows an application or board layer to attach hardware 2D acceleration
 * (such as DRW solid fills and Helium MVE + DRW textured blits) to the active
 * RGB565 ``ra8_gfx`` surface binding without coupling ``ra8_gfx`` to any
 * peripheral driver or TrustZone world.
 *
 * Any callback left ``nullptr`` or returning a non-``k_ra8_ok`` error falls
 * back transparently to the deterministic software rasterizer so callers
 * always observe bit-exact output. Rebinding or tearing down ``ra8_gfx``
 * (``ra8_gfx_init``, ``ra8_gfx_init_surface``, ``ra8_gfx_deinit``) clears any
 * installed accelerator hooks automatically.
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

#include "ra8_err.h"
#include "ra8_gfx.h"

/**
 * @struct ra8_gfx_accel_t
 * @brief Hardware-acceleration callback table bound via ::ra8_gfx_set_accel().
 *
 * @details
 * Every callback is optional (``nullptr`` selects software rendering). When
 * an RGB565 surface is bound, ``ra8_gfx_clear()``, filled ``ra8_gfx_rect()``,
 * axis-aligned ``ra8_gfx_line()``, ``ra8_gfx_blit_gray8()``, and
 * ``ra8_gfx_blit()`` invoke the matching callback first and fall back to the
 * software loop if the callback returns anything other than ``k_ra8_ok``.
 *
 * @invariant Callback pointers are either ``nullptr`` or valid callable code.
 * @invariant ``ctx`` outlives the active accelerator binding.
 *
 * @code
 * const ra8_gfx_accel_t accel = {
 *   .fill_rect  = my_drw_fill_rect,
 *   .blit_gray8 = my_mve_drw_blit_gray8,
 *   .blit       = my_mve_drw_blit,
 *   .ctx        = &my_state,
 * };
 * (void)ra8_gfx_set_accel(&accel);
 * @endcode
 *
 * @see ra8_gfx_set_accel
 * @since 0.1.0
 */
typedef struct {
  /** @brief Fill a pre-clipped rectangle ``[x, x+w) x [y, y+h)`` with 0x00RRGGBB @p color. */
  ra8_err_t (*fill_rect)(void* ctx, int32_t x, int32_t y, uint16_t w, uint16_t h, uint32_t color);
  /** @brief Blit an 8-bit grayscale image clipped to ``[clip_x0, clip_x1) x [clip_y0, clip_y1)``. */
  ra8_err_t (*blit_gray8)(void*          ctx,
                          const uint8_t* src,
                          uint16_t       src_w,
                          uint16_t       src_h,
                          int32_t        dst_x,
                          int32_t        dst_y,
                          int32_t        clip_x0,
                          int32_t        clip_y0,
                          int32_t        clip_x1,
                          int32_t        clip_y1);
  /** @brief Blit a formatted image clipped to ``[clip_x0, clip_x1) x [clip_y0, clip_y1)``. */
  ra8_err_t (*blit)(void*            ctx,
                    const void*      src,
                    uint16_t         src_w,
                    uint16_t         src_h,
                    ra8_gfx_format_t src_format,
                    int32_t          dst_x,
                    int32_t          dst_y,
                    int32_t          clip_x0,
                    int32_t          clip_y0,
                    int32_t          clip_x1,
                    int32_t          clip_y1);
  void* ctx; /**< Opaque caller context forwarded as first argument to callbacks. */
} ra8_gfx_accel_t;

/**
 * @brief Attach or detach hardware-acceleration callbacks on the bound surface.
 *
 * @details
 * Copies @p accel into ``ra8_gfx`` module state so the caller may pass a
 * stack-allocated descriptor. Passing ``nullptr`` detaches all hardware hooks
 * and restores pure software rasterization.
 *
 * @param[in] accel Accelerator callback descriptor, or ``nullptr`` to detach.
 *
 * @return ``ra8_err_t`` status code.
 * @retval k_ra8_ok                  Accelerator hooks updated (or detached).
 * @retval k_ra8_err_not_initialized ``ra8_gfx_init()`` / ``ra8_gfx_init_surface()``
 *                                   has not bound a surface.
 *
 * @pre A surface is currently bound via ``ra8_gfx_init()`` or ``ra8_gfx_init_surface()``.
 * @pre Any non-null callback in @p accel produces pixels identical to the software path.
 * @post Subsequent RGB565 fills/blits dispatch through @p accel until detached or rebound.
 * @post ``ra8_gfx_deinit()`` and subsequent init calls automatically clear the hooks.
 *
 * @note Not thread-safe; shares the single module-wide ``ra8_gfx`` binding.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t ra8_gfx_set_accel(const ra8_gfx_accel_t* accel);

#ifdef __cplusplus
}
#endif
