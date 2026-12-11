/**
 * @file er_render_accel.h
 * @brief Hardware-accelerated DRW + Helium MVE rendering adapter for the e-reader.
 * @ingroup grp_ereader
 *
 * @details
 * Bridges ``ra8_gfx``'s opt-in acceleration seam (``ra8_gfx_accel_t``) to a
 * dependency-injected DRW solid-fill backend (Secure NSC veneers on EK-RA8D2,
 * or a deterministic mock in host unit tests) paired with Cortex-M85 Helium
 * MVE direct-to-framebuffer pixel conversion
 * (``ra8_drw_mve_convert_rect_to_rgb565``).
 *
 * Solid fills (``ra8_gfx_clear``, filled ``ra8_gfx_rect``, axis-aligned
 * ``ra8_gfx_line``) dispatch through DRW solid-fill rectangles. Image blits
 * (``ra8_gfx_blit_gray8``, ``ra8_gfx_blit`` for RGB888/RGB565) clip to the
 * active clip box and convert visible rows straight into the bound RGB565
 * framebuffer using Helium MVE, avoiding double-buffering bandwidth while
 * remaining bit-exact on both silicon and host. Any error or unsupported
 * format fails closed and increments ``sw_fallbacks`` so ``ra8_gfx``
 * transparently runs the software rasterizer.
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

/**
 * @struct er_render_drw_ops_t
 * @brief Dependency-injected DRW hardware backend operations.
 *
 * @details
 * On EK-RA8D2 Non-Secure firmware these point to ``ER_NS_NSC_CALL``-wrapped
 * ``ra8_nsc_drw_*`` veneers; on host unit tests they bind a deterministic mock
 * DRW model for pixel-exact parity and error-injection verification.
 *
 * @invariant Every function pointer is non-null when passed to
 *            ::er_render_accel_init().
 *
 * @code
 * static const er_render_drw_ops_t k_ops = {
 *   .init      = my_drw_init,
 *   .fill_rect = my_drw_fill_rect,
 *   .deinit    = my_drw_deinit,
 * };
 * @endcode
 *
 * @see er_render_accel_init
 * @since 0.1.0
 */
typedef struct {
  /** @brief Initialize DRW against a framebuffer of @p height_px rows. */
  ra8_err_t (*init)(const ra8_drw_config_t* cfg, uint16_t height_px);
  /** @brief Execute a cache-coherent solid fill rectangle. */
  ra8_err_t (*fill_rect)(const ra8_drw_rect_t* rect);
  /** @brief Release DRW hardware state. */
  ra8_err_t (*deinit)(void);
} er_render_drw_ops_t;

/**
 * @struct er_render_accel_cfg_t
 * @brief Configuration descriptor passed to ::er_render_accel_init().
 *
 * @invariant ``fb_pixels`` and ``ops`` are non-null.
 * @invariant ``fb_pitch_px >= fb_width_px`` and ``fb_pixels`` is 4-byte aligned.
 *
 * @code
 * const er_render_accel_cfg_t cfg = {
 *   .fb_pixels    = s_framebuffer,
 *   .fb_width_px  = 1024U,
 *   .fb_height_px = 600U,
 *   .fb_pitch_px  = 1024U,
 *   .ops          = &k_ns_drw_ops,
 * };
 * @endcode
 *
 * @see er_render_accel_init
 * @since 0.1.0
 */
typedef struct {
  uint16_t*                  fb_pixels;    /**< Bound RGB565 framebuffer base pointer.  */
  uint16_t                   fb_width_px;  /**< Framebuffer width in pixels (>= 1).     */
  uint16_t                   fb_height_px; /**< Framebuffer height in pixels (>= 1).    */
  uint16_t                   fb_pitch_px;  /**< Framebuffer pitch in pixels (>= width). */
  const er_render_drw_ops_t* ops;          /**< DRW backend operation table.            */
} er_render_accel_cfg_t;

/**
 * @struct er_render_accel_stats_t
 * @brief Runtime diagnostic counters for DRW + Helium MVE acceleration.
 *
 * @invariant Monotonically non-decreasing counters across an initialized session.
 *
 * @see er_render_accel_get_stats
 * @since 0.1.0
 */
typedef struct {
  uint32_t drw_fills;      /**< Solid rectangles completed via DRW.             */
  uint32_t mve_blits;      /**< Clipped image blits completed via Helium MVE.   */
  uint32_t mve_pixels;     /**< Total pixels converted/blitted via Helium MVE.  */
  uint32_t sw_fallbacks;   /**< Operations declined to software fallback.       */
  bool     drw_active;     /**< True while DRW backend is bound to ``ra8_gfx``. */
  bool     mve_hw_enabled; /**< True when built with Cortex-M85 Helium MVE.     */
} er_render_accel_stats_t;

/**
 * @struct er_render_accel_t
 * @brief Caller-owned instance state for the e-reader render accelerator.
 *
 * @invariant ``initialized == false`` before init and after deinit.
 *
 * @see er_render_accel_init
 * @see er_render_accel_deinit
 * @since 0.1.0
 */
typedef struct {
  er_render_accel_cfg_t   cfg;         /**< Validated copy of caller configuration. */
  er_render_accel_stats_t stats;       /**< Live diagnostic counters.               */
  bool                    initialized; /**< True while hooks are installed.         */
} er_render_accel_t;

/**
 * @brief Initialize DRW and attach DRW + Helium MVE hooks to ``ra8_gfx``.
 *
 * @details
 * Validates @p state and @p cfg, brings up the injected DRW backend for an
 * RGB565 surface, and registers fill/blit callbacks via ``ra8_gfx_set_accel()``.
 * On any failure, tears down DRW if needed and leaves ``ra8_gfx`` on its
 * pure software path.
 *
 * @param[out] state Caller-owned accelerator state record.
 * @param[in]  cfg   Framebuffer geometry and DRW backend configuration.
 *
 * @return ``ra8_err_t`` status code.
 * @retval k_ra8_ok                  DRW active and bound to ``ra8_gfx``.
 * @retval k_ra8_err_null_ptr        @p state, @p cfg, or a required pointer was ``nullptr``.
 * @retval k_ra8_err_invalid_arg     Invalid dimensions, alignment, or pitch.
 * @retval k_ra8_err_busy            @p state is already initialized.
 * @retval k_ra8_err_not_initialized ``ra8_gfx`` has no bound surface.
 *
 * @pre ``ra8_gfx_init()`` or ``ra8_gfx_init_surface()`` has bound an RGB565 surface.
 * @pre ``cfg->fb_pixels`` is 4-byte aligned and covers ``fb_pitch_px * fb_height_px`` pixels.
 * @post On ``k_ra8_ok``, ``state->stats.drw_active`` is ``true`` and fills/blits accelerate.
 * @post On error, ``state->initialized`` is ``false`` and software rendering stays active.
 *
 * @note Not thread-safe; bind once after panel bring-up.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t er_render_accel_init(er_render_accel_t*           state,
                                             const er_render_accel_cfg_t* cfg);

/**
 * @brief Detach accelerator hooks from ``ra8_gfx`` and shut down DRW.
 *
 * @param[in,out] state Initialized accelerator state record.
 *
 * @return ``ra8_err_t`` status code.
 * @retval k_ra8_ok                  Hooks detached and DRW deinitialized.
 * @retval k_ra8_err_null_ptr        @p state was ``nullptr``.
 * @retval k_ra8_err_not_initialized @p state was not initialized.
 *
 * @pre @p state was initialized by ::er_render_accel_init().
 * @pre No draw call is concurrently executing on ``ra8_gfx``.
 * @post ``ra8_gfx`` is restored to software rendering.
 * @post ``state->initialized`` is ``false``.
 *
 * @note Not thread-safe.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t er_render_accel_deinit(er_render_accel_t* state);

/**
 * @brief Snapshot current runtime diagnostic counters.
 *
 * @param[in]  state Accelerator state record.
 * @param[out] out   Destination stats snapshot.
 *
 * @return ``ra8_err_t`` status code.
 * @retval k_ra8_ok           Snapshot copied into @p out.
 * @retval k_ra8_err_null_ptr @p state or @p out was ``nullptr``.
 *
 * @pre @p state and @p out are non-null.
 * @pre Callable before or after ::er_render_accel_init().
 * @post ``*out`` reflects the counters in @p state.
 * @post No accelerator or hardware state is modified.
 *
 * @note Safe to call from the UI render thread between draws.
 * @since 0.1.0
 */
[[nodiscard]] ra8_err_t er_render_accel_get_stats(const er_render_accel_t* state,
                                                  er_render_accel_stats_t* out);

/* ---- Non-Secure target glue (er_render_accel_ns.c) ------------------------ */

/** @brief Bring up DRW + Helium MVE acceleration on the Non-Secure e-reader panel. */
void er_render_accel_ns_setup(uint16_t* fb_pixels, uint16_t width_px, uint16_t height_px);

/** @brief Synchronize exported ``g_ns_accel_*`` telemetry counters from live state. */
void er_render_accel_ns_publish(void);

#ifdef __cplusplus
}
#endif
