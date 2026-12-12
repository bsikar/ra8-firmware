/**
 * @file er_render_accel_ns.c
 * @brief Non-Secure target glue binding ``er_render_accel`` to Secure DRW NSC veneers.
 * @ingroup grp_ereader
 *
 * @par Tag
 * [Ring 6 / APP] {World: NS}
 *
 * @details
 * Wraps the Secure ``ra8_nsc_drw_*`` veneers with ``ER_NS_NSC_CALL`` to guard
 * ``SysTick_NS`` across ThreadX PSP calls and publishes live ``g_ns_accel_*``
 * diagnostic counters for emulator and HIL inspection.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */

#include <stddef.h>
#include <stdint.h>

#include "er_ns_nsc_guard.h"
#include "er_render_accel.h"
#include "ra8_attributes.h"
#include "ra8_drw.h"
#include "ra8_err.h"
#include "ra8_nsc.h"
#include "ra8_nsc_drw.h"

/** @brief Public HIL/emulator telemetry: 1 when DRW + MVE acceleration is active. */
volatile uint32_t g_ns_accel_active = 0U;

/** @brief Public HIL/emulator telemetry: 1 when Cortex-M85 Helium MVE is compiled in. */
volatile uint32_t g_ns_accel_mve_hw = 0U;

/** @brief Public HIL/emulator telemetry: completed DRW solid rectangle fills. */
volatile uint32_t g_ns_accel_drw_fills = 0U;

/** @brief Public HIL/emulator telemetry: completed Helium MVE image blits. */
volatile uint32_t g_ns_accel_mve_blits = 0U;

/** @brief Public HIL/emulator telemetry: total pixels converted/blitted via Helium MVE. */
volatile uint32_t g_ns_accel_mve_pixels = 0U;

/** @brief Public HIL/emulator telemetry: operations that fell back to software. */
volatile uint32_t g_ns_accel_sw_fallback = 0U;

/** @brief Public HIL/emulator telemetry: status code from ``er_render_accel_init()``. */
volatile ra8_err_t g_ns_accel_init_err = k_ra8_ok;

/** @brief Active Non-Secure render accelerator state. */
static er_render_accel_t s_ns_accel = {};

/** @brief Guarded NSC adapter for ``ra8_nsc_drw_init()``. */
RA8_INTERNAL static ra8_err_t internal_ns_drw_init(const ra8_drw_config_t* cfg, uint16_t height_px)
{
  ra8_err_t err = k_ra8_ok;
  ER_NS_NSC_CALL(err, ra8_nsc_drw_init(cfg, height_px));
  return err;
}

/** @brief Guarded NSC adapter for ``ra8_nsc_drw_fill_rect()``. */
RA8_INTERNAL static ra8_err_t internal_ns_drw_fill_rect(const ra8_drw_rect_t* rect)
{
  ra8_err_t err = k_ra8_ok;
  ER_NS_NSC_CALL(err, ra8_nsc_drw_fill_rect(rect));
  return err;
}

/** @brief Guarded NSC adapter for ``ra8_nsc_drw_deinit()``. */
RA8_INTERNAL static ra8_err_t internal_ns_drw_deinit(void)
{
  ra8_err_t err = k_ra8_ok;
  ER_NS_NSC_CALL(err, ra8_nsc_drw_deinit());
  return err;
}

/** @brief Guarded NSC log emit helper for accelerator bring-up diagnostics. */
RA8_INTERNAL static void internal_ns_accel_log(const char* msg)
{
  ra8_err_t err = k_ra8_ok;
  ER_NS_NSC_CALL(err, ra8_nsc_log_emit("UI", msg));
  (void)err;
}

/** @brief Static DRW NSC operation table for the Non-Secure e-reader image. */
static const er_render_drw_ops_t k_ns_drw_ops = {
  .init      = internal_ns_drw_init,
  .fill_rect = internal_ns_drw_fill_rect,
  .deinit    = internal_ns_drw_deinit,
};

/** @brief Implementation of `er_render_accel_ns_publish()` -- export stats to globals. */
void er_render_accel_ns_publish(void)
{
  er_render_accel_stats_t stats = {};
  if (er_render_accel_get_stats(&s_ns_accel, &stats) != k_ra8_ok) {
    return;
  }
  g_ns_accel_active      = stats.drw_active ? 1U : 0U;
  g_ns_accel_mve_hw      = stats.mve_hw_enabled ? 1U : 0U;
  g_ns_accel_drw_fills   = stats.drw_fills;
  g_ns_accel_mve_blits   = stats.mve_blits;
  g_ns_accel_mve_pixels  = stats.mve_pixels;
  g_ns_accel_sw_fallback = stats.sw_fallbacks;
}

/** @brief Implementation of `er_render_accel_ns_setup()` -- initialize DRW + MVE hooks. */
void er_render_accel_ns_setup(uint16_t* fb_pixels, uint16_t width_px, uint16_t height_px)
{
  const er_render_accel_cfg_t cfg = {
    .fb_pixels    = fb_pixels,
    .fb_width_px  = width_px,
    .fb_height_px = height_px,
    .fb_pitch_px  = width_px,
    .ops          = &k_ns_drw_ops,
  };
  const ra8_err_t err = er_render_accel_init(&s_ns_accel, &cfg);
  g_ns_accel_init_err = err;
  er_render_accel_ns_publish();
  if (err == k_ra8_ok) {
    internal_ns_accel_log("Render accel active (DRW + Helium MVE)");
  } else {
    internal_ns_accel_log("Render accel unavailable; software fallback active");
  }
}
