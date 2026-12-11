/**
 * @file ra8_nsc_drw.c
 * @brief NSC veneers for the Secure-owned 2D Drawing Engine (DRW).
 *
 * @par Tag
 * [Ring 4 / NSC] {World: NSC}
 *
 * @details
 * Validates Non-Secure pointers and framebuffer spans using CMSE range checks
 * before executing cache-coherent DRW solid fills in Secure state.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */

#include "ra8_nsc_drw.h"

#include <stddef.h>
#include <stdint.h>

#include "ra8_attributes.h"
#include "ra8_cache.h"
#include "ra8_check.h"
#include "ra8_drw.h"
#include "ra8_drw_regs.h"
#include "ra8_err.h"
#include "ra8_nsc_veneer.h"

/** @brief Logging tag for the DRW NSC veneer unit. */
static const char* const s_tag = "NSCDRW";

/** @brief Bounds and wait constants for DRW NSC operations. */
typedef enum : uint32_t {
  k_nsc_drw_poll_budget = 1000000UL, /**< Bounded DRW idle poll iterations. */
  k_nsc_drw_max_dim_px  = 4096U,     /**< Maximum supported surface edge.   */
  k_nsc_drw_align_mask  = 3U,        /**< 4-byte alignment mask for DMA.    */
} nsc_drw_const_t;

/** @brief Bound Non-Secure framebuffer geometry verified at init time. */
typedef struct {
  uintptr_t fb_addr;   /**< Validated Non-Secure framebuffer base address. */
  uint16_t  pitch_px;  /**< Validated framebuffer pitch in pixels.         */
  uint16_t  height_px; /**< Validated framebuffer height in pixels.        */
  uint8_t   bpp;       /**< Bytes per pixel for the bound write format.    */
  bool      ready;     /**< True once init succeeded and before deinit.    */
} nsc_drw_state_t;

/** @brief Secure-owned shadow of the active Non-Secure DRW target surface. */
static nsc_drw_state_t s_drw_state = {};

/** @brief Map DRW write format to bytes per pixel, or 0 if unsupported. */
RA8_INTERNAL static uint8_t internal_writefmt_bpp(ra8_drw_writeformat_t fmt)
{
  if (fmt == k_ra8_drw_writefmt_a8) {
    return (uint8_t)k_ra8_drw_bytes_px_8bpp;
  }
  if ((fmt == k_ra8_drw_writefmt_rgb565) || (fmt == k_ra8_drw_writefmt_argb4444)) {
    return (uint8_t)k_ra8_drw_bytes_px_16bpp;
  }
  if (fmt == k_ra8_drw_writefmt_argb8888) {
    return (uint8_t)k_ra8_drw_bytes_px_32bpp;
  }
  return 0U;
}

/** @brief Validate that a destination rectangle fits inside the bound surface. */
RA8_INTERNAL static bool internal_rect_in_surface(int16_t x, int16_t y, uint16_t w, uint16_t h)
{
  if ((x < 0) || (y < 0) || (w < (uint16_t)k_ra8_drw_min_dim_px) ||
      (h < (uint16_t)k_ra8_drw_min_dim_px) || (w > (uint16_t)k_ra8_drw_max_width_px) ||
      (h > (uint16_t)k_ra8_drw_max_height_px)) {
    return false;
  }
  const uint32_t x_end = (uint32_t)x + (uint32_t)w;
  const uint32_t y_end = (uint32_t)y + (uint32_t)h;
  return (x_end <= (uint32_t)s_drw_state.pitch_px) && (y_end <= (uint32_t)s_drw_state.height_px);
}

/** @brief Clean+invalidate FB rows before DRW write, or invalidate afterwards. */
RA8_INTERNAL static ra8_err_t internal_sync_fb_rect(const ra8_drw_rect_t* rect, bool clean_before)
{
  const uint32_t row_bytes = (uint32_t)rect->width_px * (uint32_t)s_drw_state.bpp;
  const uint32_t pitch_b   = (uint32_t)s_drw_state.pitch_px * (uint32_t)s_drw_state.bpp;
  if ((rect->x == 0) && (rect->width_px == s_drw_state.pitch_px)) {
    const uintptr_t start = s_drw_state.fb_addr + ((uintptr_t)(uint16_t)rect->y * pitch_b);
    const uint32_t  total = (uint32_t)rect->height_px * row_bytes;
    return clean_before ? ra8_cache_dcache_clean_invalidate_by_addr((const void*)start, total)
                        : ra8_cache_dcache_invalidate_by_addr((const void*)start, total);
  }
  for (uint16_t r = 0U; r < rect->height_px; ++r) {
    const uintptr_t row_addr = s_drw_state.fb_addr +
                               ((uintptr_t)((uint16_t)rect->y + r) * pitch_b) +
                               ((uintptr_t)(uint16_t)rect->x * (uintptr_t)s_drw_state.bpp);
    const ra8_err_t rc =
      clean_before ? ra8_cache_dcache_clean_invalidate_by_addr((const void*)row_addr, row_bytes)
                   : ra8_cache_dcache_invalidate_by_addr((const void*)row_addr, row_bytes);
    if (rc != k_ra8_ok) {
      return rc;
    }
  }
  return k_ra8_ok;
}

/** @brief Implementation of `ra8_nsc_drw_init()` -- CMSE surface validation + DRW init. */
RA8_NSC_VENEER ra8_err_t ra8_nsc_drw_init(const ra8_drw_config_t* cfg, uint16_t height_px)
{
  RA8_CHECK_NULL_PTR(cfg, s_tag, "drw_init: cfg");
  RA8_NSC_CHECK_NS_RANGE_R(cfg, sizeof(*cfg));

  const ra8_drw_config_t local_cfg = *cfg;
  if (local_cfg.framebuffer_addr == 0U) {
    return k_ra8_err_null_ptr;
  }
  const uint8_t bpp = internal_writefmt_bpp(local_cfg.format);
  if ((bpp == 0U) || (local_cfg.pitch_px == 0U) || (height_px == 0U) ||
      (local_cfg.pitch_px > (uint16_t)k_nsc_drw_max_dim_px) ||
      (height_px > (uint16_t)k_nsc_drw_max_dim_px) ||
      ((local_cfg.framebuffer_addr & (uintptr_t)k_nsc_drw_align_mask) != 0U)) {
    return k_ra8_err_invalid_arg;
  }

  const uint32_t fb_bytes = (uint32_t)local_cfg.pitch_px * (uint32_t)height_px * (uint32_t)bpp;
  RA8_NSC_CHECK_NS_RANGE_RW((void*)local_cfg.framebuffer_addr, fb_bytes);

  const ra8_err_t err = ra8_drw_init(&local_cfg);
  if (err != k_ra8_ok) {
    s_drw_state = (nsc_drw_state_t){};
    return err;
  }

  s_drw_state = (nsc_drw_state_t){
    .fb_addr   = local_cfg.framebuffer_addr,
    .pitch_px  = local_cfg.pitch_px,
    .height_px = height_px,
    .bpp       = bpp,
    .ready     = true,
  };
  return k_ra8_ok;
}

/** @brief Implementation of `ra8_nsc_drw_fill_rect()` -- cache-coherent solid fill. */
RA8_NSC_VENEER ra8_err_t ra8_nsc_drw_fill_rect(const ra8_drw_rect_t* rect)
{
  RA8_CHECK_NULL_PTR(rect, s_tag, "drw_fill: rect");
  if (!s_drw_state.ready) {
    return k_ra8_err_not_initialized;
  }
  RA8_NSC_CHECK_NS_RANGE_R(rect, sizeof(*rect));

  const ra8_drw_rect_t local_rect = *rect;
  if (!internal_rect_in_surface(local_rect.x,
                                local_rect.y,
                                local_rect.width_px,
                                local_rect.height_px)) {
    return k_ra8_err_invalid_arg;
  }

  ra8_err_t rc = internal_sync_fb_rect(&local_rect, true);
  if (rc != k_ra8_ok) {
    return rc;
  }
  rc = ra8_drw_fill_rect(&local_rect);
  if (rc == k_ra8_ok) {
    rc = ra8_drw_wait_idle((uint32_t)k_nsc_drw_poll_budget);
  }
  const ra8_err_t inv_rc = internal_sync_fb_rect(&local_rect, false);
  return (rc != k_ra8_ok) ? rc : inv_rc;
}

/** @brief Implementation of `ra8_nsc_drw_deinit()` -- clear state and gate DRW. */
RA8_NSC_VENEER ra8_err_t ra8_nsc_drw_deinit(void)
{
  s_drw_state = (nsc_drw_state_t){};
  return ra8_drw_deinit();
}
