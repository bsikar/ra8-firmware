/**
 * @file ra8_drw_mve_blit.c
 * @brief Clipped MVE-staged DRW band-blitter for single-world targets.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */

#include <stddef.h>
#include <stdint.h>

#include "ra8_attributes.h"
#include "ra8_cache.h"
#include "ra8_check.h"
#include "ra8_drw.h"
#include "ra8_drw_mve.h"
#include "ra8_drw_regs.h"
#include "ra8_err.h"

/** @brief Logging tag for the DRW MVE band-blit adapter. */
static const char* const s_tag = "DRW";

/** @brief Default polling budget for DRW idle waits. */
typedef enum : uint32_t {
  k_mve_blit_default_budget = 1000000UL, /**< Default DRW wait_idle poll iterations. */
} drw_mve_blit_const_t;

/** @brief Compute viewport intersection and clipped source offsets. */
RA8_INTERNAL static bool internal_clip_rect(const ra8_drw_mve_band_blit_t* blit,
                                            ra8_drw_rect_t*                out_rect,
                                            uint16_t*                      out_sx,
                                            uint16_t*                      out_sy)
{
  const int32_t x0 = (blit->dst_x > 0) ? blit->dst_x : 0;
  const int32_t y0 = (blit->dst_y > 0) ? blit->dst_y : 0;
  const int32_t rx = blit->dst_x + (int32_t)blit->src_w;
  const int32_t ry = blit->dst_y + (int32_t)blit->src_h;
  const int32_t x1 = (rx < (int32_t)blit->view_w) ? rx : (int32_t)blit->view_w;
  const int32_t y1 = (ry < (int32_t)blit->view_h) ? ry : (int32_t)blit->view_h;
  if ((x0 >= x1) || (y0 >= y1)) {
    return false;
  }
  out_rect->x              = (int16_t)x0;
  out_rect->y              = (int16_t)y0;
  out_rect->width_px       = (uint16_t)(x1 - x0);
  out_rect->height_px      = (uint16_t)(y1 - y0);
  out_rect->color_argb8888 = 0UL;
  *out_sx                  = (uint16_t)(x0 - blit->dst_x);
  *out_sy                  = (uint16_t)(y0 - blit->dst_y);
  return true;
}

/** @brief Clean+invalidate FB rows before DRW write, or invalidate after DRW write. */
RA8_INTERNAL static ra8_err_t internal_sync_fb_region(uint16_t*             fb_ptr,
                                                      uint16_t              fb_pitch_px,
                                                      const ra8_drw_rect_t* rect,
                                                      bool                  clean_before)
{
  if (fb_ptr == nullptr) {
    return k_ra8_ok;
  }
  const uint32_t row_bytes = (uint32_t)rect->width_px * (uint32_t)sizeof(uint16_t);
  if ((rect->x == 0) && (rect->width_px == fb_pitch_px)) {
    const size_t   start = (size_t)rect->y * (size_t)fb_pitch_px;
    const uint32_t total = (uint32_t)rect->height_px * row_bytes;
    return clean_before ? ra8_cache_dcache_clean_invalidate_by_addr(&fb_ptr[start], total)
                        : ra8_cache_dcache_invalidate_by_addr(&fb_ptr[start], total);
  }
  for (uint16_t r = 0U; r < rect->height_px; ++r) {
    const size_t    off = ((size_t)(rect->y + (int16_t)r) * (size_t)fb_pitch_px) + (size_t)rect->x;
    const ra8_err_t rc  = clean_before
                            ? ra8_cache_dcache_clean_invalidate_by_addr(&fb_ptr[off], row_bytes)
                            : ra8_cache_dcache_invalidate_by_addr(&fb_ptr[off], row_bytes);
    if (rc != k_ra8_ok) {
      return rc;
    }
  }
  return k_ra8_ok;
}

/** @brief Program DRW texture, blit sub-rectangle, wait idle, and clear texture bit. */
RA8_INTERNAL static ra8_err_t internal_drw_exec_tex_blit(uint32_t              tex_addr,
                                                         uint16_t              tex_w,
                                                         uint16_t              tex_h,
                                                         uint16_t              src_x,
                                                         uint16_t              src_y,
                                                         const ra8_drw_rect_t* dst_rect,
                                                         uint16_t*             fb_ptr,
                                                         uint16_t              fb_pitch_px,
                                                         uint32_t              budget)
{
  const ra8_drw_texture_t tex = {
    .base_addr        = tex_addr,
    .pitch_px         = tex_w,
    .u_mask           = (uint16_t)(tex_w - 1U),
    .v_mask           = (uint32_t)tex_w * ((uint32_t)tex_h - 1U),
    .format           = k_ra8_drw_readfmt_rgb565,
    .clamp_x          = true,
    .clamp_y          = true,
    .filter_x         = false,
    .filter_y         = false,
    .enable_clut      = false,
    .clut_565         = false,
    .clut_offset      = 0U,
    .enable_color_key = false,
    .color_key_rgb    = 0UL,
    .enable_rle       = false,
    .rle_pixel_width  = k_ra8_drw_rle_1byte,
  };
  ra8_err_t rc = internal_sync_fb_region(fb_ptr, fb_pitch_px, dst_rect, true);
  if (rc != k_ra8_ok) {
    return rc;
  }
  rc = ra8_drw_set_texture(&tex);
  if (rc != k_ra8_ok) {
    return rc;
  }
  rc = ra8_drw_blit_textured_subrect(dst_rect, src_x, src_y);
  if (rc == k_ra8_ok) {
    rc = ra8_drw_wait_idle(budget);
  }
  (void)ra8_drw_clear_texture();
  if (rc == k_ra8_ok) {
    rc = internal_sync_fb_region(fb_ptr, fb_pitch_px, dst_rect, false);
  }
  return rc;
}

/** @brief Stage MVE conversion into caller buffer in strips and blit through DRW. */
RA8_INTERNAL static ra8_err_t internal_blit_staged(const ra8_drw_mve_band_blit_t* blit,
                                                   const ra8_drw_rect_t*          clip,
                                                   uint16_t                       sx,
                                                   uint16_t                       sy,
                                                   uint32_t                       budget)
{
  if ((blit->stage_cap_px < (uint32_t)clip->width_px)) {
    return k_ra8_err_invalid_size;
  }
  const uint32_t max_rows_u32 = blit->stage_cap_px / (uint32_t)clip->width_px;
  uint16_t       max_rows =
    (max_rows_u32 > (uint32_t)clip->height_px) ? clip->height_px : (uint16_t)max_rows_u32;
  if (max_rows > (uint16_t)k_ra8_drw_max_height_px) {
    max_rows = (uint16_t)k_ra8_drw_max_height_px;
  }
  const uint32_t tex_addr =
    (blit->stage_tex_addr != 0UL) ? blit->stage_tex_addr : (uint32_t)(uintptr_t)blit->stage_565;
  for (uint16_t row = 0U; row < clip->height_px; row = (uint16_t)(row + max_rows)) {
    const uint16_t                rem  = (uint16_t)(clip->height_px - row);
    const uint16_t                h    = (rem < max_rows) ? rem : max_rows;
    const ra8_drw_mve_rect_conv_t conv = {
      .src           = blit->src_pixels,
      .dst           = blit->stage_565,
      .src_stride_px = blit->src_w,
      .dst_stride_px = clip->width_px,
      .src_x         = sx,
      .src_y         = (uint16_t)(sy + row),
      .width_px      = clip->width_px,
      .height_px     = h,
      .src_bpp       = blit->src_bpp,
    };
    ra8_err_t rc = ra8_drw_mve_convert_rect_to_rgb565(&conv);
    if (rc != k_ra8_ok) {
      return rc;
    }
    const uint32_t clean_bytes =
      (uint32_t)clip->width_px * (uint32_t)h * (uint32_t)sizeof(uint16_t);
    rc = ra8_cache_dcache_clean_by_addr(blit->stage_565, clean_bytes);
    if (rc != k_ra8_ok) {
      return rc;
    }
    const ra8_drw_rect_t dst = {
      .x              = clip->x,
      .y              = (int16_t)(clip->y + (int16_t)row),
      .width_px       = clip->width_px,
      .height_px      = h,
      .color_argb8888 = 0UL,
    };
    rc = internal_drw_exec_tex_blit(tex_addr,
                                    clip->width_px,
                                    h,
                                    0U,
                                    0U,
                                    &dst,
                                    blit->fb_ptr,
                                    blit->fb_pitch_px,
                                    budget);
    if (rc != k_ra8_ok) {
      return rc;
    }
  }
  return k_ra8_ok;
}

/** @brief Implementation of `ra8_drw_mve_blit_band()` -- clip, convert/cache-sync, DRW blit. */
[[nodiscard]] ra8_err_t ra8_drw_mve_blit_band(const ra8_drw_mve_band_blit_t* blit)
{
  RA8_CHECK_NULL_PTR(blit, s_tag, "blit must not be nullptr");
  RA8_CHECK_NULL_PTR(blit->src_pixels, s_tag, "blit->src_pixels must not be nullptr");
  if ((blit->src_w == 0U) || (blit->src_h == 0U) || (blit->view_w == 0U) || (blit->view_h == 0U) ||
      (blit->src_bpp < (uint8_t)k_ra8_drw_px_bpp_gray8) ||
      (blit->src_bpp > (uint8_t)k_ra8_drw_px_bpp_rgba8888)) {
    return k_ra8_err_invalid_arg;
  }
  ra8_drw_rect_t clip = {};
  uint16_t       sx   = 0U;
  uint16_t       sy   = 0U;
  if (!internal_clip_rect(blit, &clip, &sx, &sy)) {
    return k_ra8_ok;
  }
  if ((blit->fb_ptr != nullptr) &&
      ((uint32_t)clip.x + (uint32_t)clip.width_px > (uint32_t)blit->fb_pitch_px)) {
    return k_ra8_err_invalid_arg;
  }
  const uint32_t budget =
    (blit->poll_budget != 0UL) ? blit->poll_budget : (uint32_t)k_mve_blit_default_budget;
  if ((blit->src_bpp == (uint8_t)k_ra8_drw_px_bpp_rgb565) && (blit->stage_565 == nullptr)) {
    const uint32_t src_bytes =
      (uint32_t)blit->src_w * (uint32_t)blit->src_h * (uint32_t)sizeof(uint16_t);
    const ra8_err_t rc = ra8_cache_dcache_clean_by_addr(blit->src_pixels, src_bytes);
    if (rc != k_ra8_ok) {
      return rc;
    }
    const uint32_t tex_addr =
      (blit->src_tex_addr != 0UL) ? blit->src_tex_addr : (uint32_t)(uintptr_t)blit->src_pixels;
    return internal_drw_exec_tex_blit(tex_addr,
                                      blit->src_w,
                                      blit->src_h,
                                      sx,
                                      sy,
                                      &clip,
                                      blit->fb_ptr,
                                      blit->fb_pitch_px,
                                      budget);
  }
  RA8_CHECK_NULL_PTR(blit->stage_565, s_tag, "blit->stage_565 must not be nullptr");
  return internal_blit_staged(blit, &clip, sx, sy, budget);
}
