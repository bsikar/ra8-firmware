/**
 * @file er_render_accel.c
 * @brief Portable DRW + Helium MVE acceleration adapter for ``ra8_gfx``.
 * @ingroup grp_ereader
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */

#include "er_render_accel.h"

#include <stddef.h>
#include <stdint.h>

#include "ra8_attributes.h"
#include "ra8_drw.h"
#include "ra8_drw_mve.h"
#include "ra8_drw_regs.h"
#include "ra8_err.h"
#include "ra8_gfx.h"
#include "ra8_gfx_accel.h"

/** @brief Internal constants for opaque alpha packing and alignment validation. */
typedef enum : uint32_t {
  k_er_accel_alpha_opaque = 0xFF000000UL, /**< Opaque alpha byte for DRW COLOR1. */
  k_er_accel_rgb_mask     = 0x00FFFFFFUL, /**< RGB channel mask for DRW COLOR1.  */
  k_er_accel_align_mask   = 3U,           /**< 4-byte alignment mask for DMA.    */
} er_accel_const_t;

/** @brief Clipped visible rectangle and source offsets for a 2D blit. */
typedef struct {
  int16_t  dst_x;  /**< Clipped destination X coordinate. */
  int16_t  dst_y;  /**< Clipped destination Y coordinate. */
  uint16_t src_x;  /**< Clipped source X offset.          */
  uint16_t src_y;  /**< Clipped source Y offset.          */
  uint16_t width;  /**< Clipped width in pixels.          */
  uint16_t height; /**< Clipped height in pixels.         */
} er_accel_clip_t;

/** @brief Validate configuration pointers, geometry, and DMA alignment. */
RA8_INTERNAL static ra8_err_t internal_validate_cfg(const er_render_accel_cfg_t* cfg)
{
  if ((cfg == nullptr) || (cfg->fb_pixels == nullptr) || (cfg->ops == nullptr)) {
    return k_ra8_err_null_ptr;
  }
  if ((cfg->ops->init == nullptr) || (cfg->ops->fill_rect == nullptr) ||
      (cfg->ops->deinit == nullptr)) {
    return k_ra8_err_null_ptr;
  }
  if ((cfg->fb_width_px == 0U) || (cfg->fb_height_px == 0U) ||
      (cfg->fb_pitch_px < cfg->fb_width_px)) {
    return k_ra8_err_invalid_arg;
  }
  if (((uintptr_t)cfg->fb_pixels & (uintptr_t)k_er_accel_align_mask) != 0U) {
    return k_ra8_err_invalid_arg;
  }
  return k_ra8_ok;
}

/** @brief Intersect a source blit box with the active clip box. */
RA8_INTERNAL static bool internal_clip_blit(uint16_t         src_w,
                                            uint16_t         src_h,
                                            int32_t          dst_x,
                                            int32_t          dst_y,
                                            int32_t          clip_x0,
                                            int32_t          clip_y0,
                                            int32_t          clip_x1,
                                            int32_t          clip_y1,
                                            er_accel_clip_t* out)
{
  const int32_t x0 = (dst_x > clip_x0) ? dst_x : clip_x0;
  const int32_t y0 = (dst_y > clip_y0) ? dst_y : clip_y0;
  const int32_t rx = dst_x + (int32_t)src_w;
  const int32_t ry = dst_y + (int32_t)src_h;
  const int32_t x1 = (rx < clip_x1) ? rx : clip_x1;
  const int32_t y1 = (ry < clip_y1) ? ry : clip_y1;
  if ((x0 >= x1) || (y0 >= y1)) {
    return false;
  }
  out->dst_x  = (int16_t)x0;
  out->dst_y  = (int16_t)y0;
  out->src_x  = (uint16_t)(x0 - dst_x);
  out->src_y  = (uint16_t)(y0 - dst_y);
  out->width  = (uint16_t)(x1 - x0);
  out->height = (uint16_t)(y1 - y0);
  return true;
}

/** @brief Convert a clipped source sub-rectangle directly into the RGB565 FB via Helium MVE. */
RA8_INTERNAL static ra8_err_t internal_blit_mve(er_render_accel_t*     state,
                                                const uint8_t*         src,
                                                uint16_t               src_w,
                                                uint8_t                src_bpp,
                                                const er_accel_clip_t* clip)
{
  if ((clip->dst_x < 0) || (clip->dst_y < 0) ||
      (((uint32_t)clip->dst_x + (uint32_t)clip->width) > (uint32_t)state->cfg.fb_width_px) ||
      (((uint32_t)clip->dst_y + (uint32_t)clip->height) > (uint32_t)state->cfg.fb_height_px)) {
    state->stats.sw_fallbacks++;
    return k_ra8_err_invalid_arg;
  }
  const size_t dst_off = ((size_t)(uint16_t)clip->dst_y * (size_t)state->cfg.fb_pitch_px) +
                         (size_t)(uint16_t)clip->dst_x;
  const ra8_drw_mve_rect_conv_t conv = {
    .src           = src,
    .dst           = &state->cfg.fb_pixels[dst_off],
    .src_stride_px = src_w,
    .dst_stride_px = state->cfg.fb_pitch_px,
    .src_x         = clip->src_x,
    .src_y         = clip->src_y,
    .width_px      = clip->width,
    .height_px     = clip->height,
    .src_bpp       = src_bpp,
  };
  const ra8_err_t rc = ra8_drw_mve_convert_rect_to_rgb565(&conv);
  if (rc != k_ra8_ok) {
    state->stats.sw_fallbacks++;
    return rc;
  }
  state->stats.mve_blits++;
  state->stats.mve_pixels += (uint32_t)clip->width * (uint32_t)clip->height;
  return k_ra8_ok;
}

/** @brief ``ra8_gfx_accel_t.fill_rect`` hook routing solid fills through DRW. */
RA8_INTERNAL static ra8_err_t internal_accel_fill_rect(void*    raw_ctx,
                                                       int32_t  x,
                                                       int32_t  y,
                                                       uint16_t w,
                                                       uint16_t h,
                                                       uint32_t color)
{
  er_render_accel_t* state = (er_render_accel_t*)raw_ctx;
  if ((state == nullptr) || !state->initialized) {
    return k_ra8_err_not_initialized;
  }
  if ((x < 0) || (y < 0) || (w == 0U) || (h == 0U) || (w > (uint16_t)k_ra8_drw_max_width_px) ||
      (h > (uint16_t)k_ra8_drw_max_height_px) ||
      (((uint32_t)x + (uint32_t)w) > (uint32_t)state->cfg.fb_width_px) ||
      (((uint32_t)y + (uint32_t)h) > (uint32_t)state->cfg.fb_height_px)) {
    state->stats.sw_fallbacks++;
    return k_ra8_err_invalid_arg;
  }
  const ra8_drw_rect_t rect = {
    .x              = (int16_t)x,
    .y              = (int16_t)y,
    .width_px       = w,
    .height_px      = h,
    .color_argb8888 = (uint32_t)k_er_accel_alpha_opaque | (color & (uint32_t)k_er_accel_rgb_mask),
  };
  const ra8_err_t rc = state->cfg.ops->fill_rect(&rect);
  if (rc != k_ra8_ok) {
    state->stats.sw_fallbacks++;
    return rc;
  }
  state->stats.drw_fills++;
  return k_ra8_ok;
}

/** @brief ``ra8_gfx_accel_t.blit_gray8`` hook using Helium MVE gray8->RGB565. */
RA8_INTERNAL static ra8_err_t internal_accel_blit_gray8(void*          raw_ctx,
                                                        const uint8_t* src,
                                                        uint16_t       src_w,
                                                        uint16_t       src_h,
                                                        int32_t        dst_x,
                                                        int32_t        dst_y,
                                                        int32_t        clip_x0,
                                                        int32_t        clip_y0,
                                                        int32_t        clip_x1,
                                                        int32_t        clip_y1)
{
  er_render_accel_t* state = (er_render_accel_t*)raw_ctx;
  if ((state == nullptr) || !state->initialized) {
    return k_ra8_err_not_initialized;
  }
  er_accel_clip_t clip = {};
  if (!internal_clip_blit(src_w, src_h, dst_x, dst_y, clip_x0, clip_y0, clip_x1, clip_y1, &clip)) {
    return k_ra8_ok;
  }
  return internal_blit_mve(state, src, src_w, (uint8_t)k_ra8_drw_px_bpp_gray8, &clip);
}

/** @brief ``ra8_gfx_accel_t.blit`` hook using Helium MVE RGB888/RGB565 conversion. */
RA8_INTERNAL static ra8_err_t internal_accel_blit(void*            raw_ctx,
                                                  const void*      src,
                                                  uint16_t         src_w,
                                                  uint16_t         src_h,
                                                  ra8_gfx_format_t src_format,
                                                  int32_t          dst_x,
                                                  int32_t          dst_y,
                                                  int32_t          clip_x0,
                                                  int32_t          clip_y0,
                                                  int32_t          clip_x1,
                                                  int32_t          clip_y1)
{
  er_render_accel_t* state = (er_render_accel_t*)raw_ctx;
  if ((state == nullptr) || !state->initialized) {
    return k_ra8_err_not_initialized;
  }
  uint8_t bpp = 0U;
  if (src_format == k_ra8_gfx_format_rgb888) {
    bpp = (uint8_t)k_ra8_drw_px_bpp_rgb888;
  } else if (src_format == k_ra8_gfx_format_rgb565) {
    bpp = (uint8_t)k_ra8_drw_px_bpp_rgb565;
  } else {
    state->stats.sw_fallbacks++;
    return k_ra8_err_not_supported;
  }
  er_accel_clip_t clip = {};
  if (!internal_clip_blit(src_w, src_h, dst_x, dst_y, clip_x0, clip_y0, clip_x1, clip_y1, &clip)) {
    return k_ra8_ok;
  }
  return internal_blit_mve(state, (const uint8_t*)src, src_w, bpp, &clip);
}

/** @brief Implementation of `er_render_accel_init()` -- DRW bring-up and gfx hook bind. */
ra8_err_t er_render_accel_init(er_render_accel_t* state, const er_render_accel_cfg_t* cfg)
{
  if (state == nullptr) {
    return k_ra8_err_null_ptr;
  }
  if (state->initialized) {
    return k_ra8_err_busy;
  }
  ra8_err_t err = internal_validate_cfg(cfg);
  if (err != k_ra8_ok) {
    return err;
  }

  *state                        = (er_render_accel_t){};
  state->cfg                    = *cfg;
  state->stats.mve_hw_enabled   = ra8_drw_mve_is_hardware_enabled();
  const ra8_drw_config_t drw_cf = {
    .framebuffer_addr       = (uintptr_t)cfg->fb_pixels,
    .pitch_px               = cfg->fb_pitch_px,
    .format                 = k_ra8_drw_writefmt_rgb565,
    .enable_caches          = false,
    .enable_buffered_writes = false,
  };
  err = cfg->ops->init(&drw_cf, cfg->fb_height_px);
  if (err != k_ra8_ok) {
    return err;
  }

  state->initialized         = true;
  state->stats.drw_active    = true;
  const ra8_gfx_accel_t hook = {
    .fill_rect  = internal_accel_fill_rect,
    .blit_gray8 = internal_accel_blit_gray8,
    .blit       = internal_accel_blit,
    .ctx        = state,
  };
  err = ra8_gfx_set_accel(&hook);
  if (err != k_ra8_ok) {
    (void)cfg->ops->deinit();
    state->initialized      = false;
    state->stats.drw_active = false;
    return err;
  }
  return k_ra8_ok;
}

/** @brief Implementation of `er_render_accel_deinit()` -- unhook gfx and release DRW. */
ra8_err_t er_render_accel_deinit(er_render_accel_t* state)
{
  if (state == nullptr) {
    return k_ra8_err_null_ptr;
  }
  if (!state->initialized) {
    return k_ra8_err_not_initialized;
  }
  (void)ra8_gfx_set_accel(nullptr);
  const ra8_err_t err     = state->cfg.ops->deinit();
  state->initialized      = false;
  state->stats.drw_active = false;
  return err;
}

/** @brief Implementation of `er_render_accel_get_stats()` -- copy diagnostic counters. */
ra8_err_t er_render_accel_get_stats(const er_render_accel_t* state, er_render_accel_stats_t* out)
{
  if ((state == nullptr) || (out == nullptr)) {
    return k_ra8_err_null_ptr;
  }
  *out = state->stats;
  return k_ra8_ok;
}
