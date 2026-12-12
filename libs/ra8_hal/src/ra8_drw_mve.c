/**
 * @file ra8_drw_mve.c
 * @brief Helium MVE pixel-format converters (RGB888/Gray8/RGBA8888 -> RGB565).
 *
 * @details
 * Pure CPU vectorized pixel conversion routines using Cortex-M85 Helium MVE
 * intrinsics when compiled with ``__ARM_FEATURE_MVE`` and bit-exact scalar
 * loops on host builds. Free of peripheral MMIO or cache dependencies so both
 * Secure and Non-Secure images can link these routines directly.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 */

#include <stddef.h>
#include <stdint.h>

#if defined(__ARM_FEATURE_MVE) && (__ARM_FEATURE_MVE >= 1)
#include <arm_mve.h>
#endif

#include "ra8_attributes.h"
#include "ra8_check.h"
#include "ra8_drw_mve.h"
#include "ra8_err.h"

/** @brief Logging tag for the DRW MVE pixel-conversion seam. */
static const char* const s_tag = "DRW";

/** @brief Default constants for MVE pixel conversion. */
typedef enum : uint32_t {
  k_mve_lanes_16 = 8U,  /**< Eight 16-bit lanes per 128-bit Q reg. */
  k_mve_r5_shift = 3U,  /**< Red MSB alignment to 5 bits.          */
  k_mve_g6_shift = 2U,  /**< Green MSB alignment to 6 bits.        */
  k_mve_b5_shift = 3U,  /**< Blue MSB alignment to 5 bits.         */
  k_mve_r5_pos   = 11U, /**< RGB565 red bit position.              */
  k_mve_g6_pos   = 5U,  /**< RGB565 green bit position.            */
} drw_mve_const_t;

#if !defined(__ARM_FEATURE_MVE) || (__ARM_FEATURE_MVE < 1)
/** @brief Pack scalar R8/G8/B8 into little-endian RGB565. */
RA8_INTERNAL static inline uint16_t internal_pack_rgb565(uint8_t r, uint8_t g, uint8_t b)
{
  const uint16_t r5 = (uint16_t)((uint32_t)(r >> k_mve_r5_shift) << k_mve_r5_pos);
  const uint16_t g6 = (uint16_t)((uint32_t)(g >> k_mve_g6_shift) << k_mve_g6_pos);
  const uint16_t b5 = (uint16_t)(b >> k_mve_b5_shift);
  return (uint16_t)(r5 | g6 | b5);
}
#endif

#if defined(__ARM_FEATURE_MVE) && (__ARM_FEATURE_MVE >= 1)
/** @brief Convert R, G, B 8-lane u16 vectors to packed RGB565 and store predicated. */
RA8_INTERNAL static inline void internal_mve_pack_store_rgb565(uint16_t*    dst,
                                                               uint16x8_t   rv,
                                                               uint16x8_t   gv,
                                                               uint16x8_t   bv,
                                                               mve_pred16_t pred)
{
  const uint16x8_t r5 =
    vshlq_n_u16(vshrq_n_u16(rv, (int32_t)k_mve_r5_shift), (int32_t)k_mve_r5_pos);
  const uint16x8_t g6 =
    vshlq_n_u16(vshrq_n_u16(gv, (int32_t)k_mve_g6_shift), (int32_t)k_mve_g6_pos);
  const uint16x8_t b5  = vshrq_n_u16(bv, (int32_t)k_mve_b5_shift);
  const uint16x8_t out = vorrq_u16(vorrq_u16(r5, g6), b5);
  vstrhq_p_u16(dst, out, pred);
}

/** @brief Helium MVE strided RGB888/RGBA8888 gather-convert loop. */
RA8_INTERNAL static void internal_mve_rgb_strided_to_rgb565(const uint8_t*  src,
                                                            uint16_t*       dst,
                                                            uint32_t        pixel_count,
                                                            uint32_t        bpp,
                                                            const uint16_t* off_table)
{
  const uint16x8_t off    = vldrhq_u16(off_table);
  const uint32_t   blocks = ((pixel_count - 1U) / (uint32_t)k_mve_lanes_16) + 1U;
  for (uint32_t blk = 0U; blk < blocks; ++blk) {
    const uint32_t     idx  = blk * (uint32_t)k_mve_lanes_16;
    const uint32_t     rem  = pixel_count - idx;
    const mve_pred16_t pred = vctp16q(rem);
    const uint8_t*     p    = &src[(size_t)idx * (size_t)bpp];
    const uint16x8_t   rv   = vldrbq_gather_offset_z_u16(p, off, pred);
    const uint16x8_t   gv   = vldrbq_gather_offset_z_u16(p + 1U, off, pred);
    const uint16x8_t   bv   = vldrbq_gather_offset_z_u16(p + 2U, off, pred);
    internal_mve_pack_store_rgb565(&dst[idx], rv, gv, bv, pred);
  }
}
#endif

/** @brief Implementation of `ra8_drw_mve_rgb888_to_rgb565()` -- MVE gather / scalar loop. */
[[nodiscard]] ra8_err_t
ra8_drw_mve_rgb888_to_rgb565(const uint8_t* src, uint16_t* dst, uint32_t pixel_count)
{
  RA8_CHECK_NULL_PTR(src, s_tag, "src must not be nullptr");
  RA8_CHECK_NULL_PTR(dst, s_tag, "dst must not be nullptr");
  if (pixel_count == 0U) {
    return k_ra8_ok;
  }
#if defined(__ARM_FEATURE_MVE) && (__ARM_FEATURE_MVE >= 1)
  static const uint16_t k_off_rgb888[k_mve_lanes_16] = {
    0U,
    3U,
    6U,
    9U,
    12U,
    15U,
    18U,
    21U,
  };
  internal_mve_rgb_strided_to_rgb565(src,
                                     dst,
                                     pixel_count,
                                     (uint32_t)k_ra8_drw_px_bpp_rgb888,
                                     k_off_rgb888);
#else
  for (uint32_t i = 0U; i < pixel_count; ++i) {
    const size_t base = (size_t)i * (size_t)k_ra8_drw_px_bpp_rgb888;
    dst[i]            = internal_pack_rgb565(src[base], src[base + 1U], src[base + 2U]);
  }
#endif
  return k_ra8_ok;
}

/** @brief Implementation of `ra8_drw_mve_gray8_to_rgb565()` -- MVE widening load / scalar. */
[[nodiscard]] ra8_err_t
ra8_drw_mve_gray8_to_rgb565(const uint8_t* src, uint16_t* dst, uint32_t pixel_count)
{
  RA8_CHECK_NULL_PTR(src, s_tag, "src must not be nullptr");
  RA8_CHECK_NULL_PTR(dst, s_tag, "dst must not be nullptr");
  if (pixel_count == 0U) {
    return k_ra8_ok;
  }
#if defined(__ARM_FEATURE_MVE) && (__ARM_FEATURE_MVE >= 1)
  const uint32_t blocks = ((pixel_count - 1U) / (uint32_t)k_mve_lanes_16) + 1U;
  for (uint32_t blk = 0U; blk < blocks; ++blk) {
    const uint32_t     idx  = blk * (uint32_t)k_mve_lanes_16;
    const uint32_t     rem  = pixel_count - idx;
    const mve_pred16_t pred = vctp16q(rem);
    const uint16x8_t   gv   = vldrbq_z_u16(&src[idx], pred);
    internal_mve_pack_store_rgb565(&dst[idx], gv, gv, gv, pred);
  }
#else
  for (uint32_t i = 0U; i < pixel_count; ++i) {
    const uint8_t y = src[i];
    dst[i]          = internal_pack_rgb565(y, y, y);
  }
#endif
  return k_ra8_ok;
}

/** @brief Implementation of `ra8_drw_mve_rgba8888_to_rgb565()` -- MVE stride-4 gather / scalar. */
[[nodiscard]] ra8_err_t
ra8_drw_mve_rgba8888_to_rgb565(const uint8_t* src, uint16_t* dst, uint32_t pixel_count)
{
  RA8_CHECK_NULL_PTR(src, s_tag, "src must not be nullptr");
  RA8_CHECK_NULL_PTR(dst, s_tag, "dst must not be nullptr");
  if (pixel_count == 0U) {
    return k_ra8_ok;
  }
#if defined(__ARM_FEATURE_MVE) && (__ARM_FEATURE_MVE >= 1)
  static const uint16_t k_off_rgba8888[k_mve_lanes_16] = {
    0U,
    4U,
    8U,
    12U,
    16U,
    20U,
    24U,
    28U,
  };
  internal_mve_rgb_strided_to_rgb565(src,
                                     dst,
                                     pixel_count,
                                     (uint32_t)k_ra8_drw_px_bpp_rgba8888,
                                     k_off_rgba8888);
#else
  for (uint32_t i = 0U; i < pixel_count; ++i) {
    const size_t base = (size_t)i * (size_t)k_ra8_drw_px_bpp_rgba8888;
    dst[i]            = internal_pack_rgb565(src[base], src[base + 1U], src[base + 2U]);
  }
#endif
  return k_ra8_ok;
}

/** @brief Convert one packed row segment by bpp into RGB565. */
RA8_INTERNAL static ra8_err_t
internal_convert_row(const uint8_t* src, uint16_t* dst, uint32_t count, uint8_t bpp)
{
  if (bpp == (uint8_t)k_ra8_drw_px_bpp_gray8) {
    return ra8_drw_mve_gray8_to_rgb565(src, dst, count);
  }
  if (bpp == (uint8_t)k_ra8_drw_px_bpp_rgb565) {
    for (uint32_t i = 0U; i < count; ++i) {
      const size_t idx = (size_t)i * 2U;
      dst[i]           = (uint16_t)((uint16_t)src[idx] | (uint16_t)((uint32_t)src[idx + 1U] << 8U));
    }
    return k_ra8_ok;
  }
  if (bpp == (uint8_t)k_ra8_drw_px_bpp_rgb888) {
    return ra8_drw_mve_rgb888_to_rgb565(src, dst, count);
  }
  if (bpp == (uint8_t)k_ra8_drw_px_bpp_rgba8888) {
    return ra8_drw_mve_rgba8888_to_rgb565(src, dst, count);
  }
  return k_ra8_err_invalid_arg;
}

/** @brief Implementation of `ra8_drw_mve_convert_rect_to_rgb565()` -- row-wise dispatch. */
[[nodiscard]] ra8_err_t ra8_drw_mve_convert_rect_to_rgb565(const ra8_drw_mve_rect_conv_t* conv)
{
  RA8_CHECK_NULL_PTR(conv, s_tag, "conv must not be nullptr");
  RA8_CHECK_NULL_PTR(conv->src, s_tag, "conv->src must not be nullptr");
  RA8_CHECK_NULL_PTR(conv->dst, s_tag, "conv->dst must not be nullptr");
  if ((conv->width_px == 0U) || (conv->height_px == 0U) ||
      ((uint32_t)conv->src_x + (uint32_t)conv->width_px > (uint32_t)conv->src_stride_px) ||
      (conv->width_px > conv->dst_stride_px)) {
    return k_ra8_err_invalid_arg;
  }
  for (uint16_t r = 0U; r < conv->height_px; ++r) {
    const size_t src_off =
      (((size_t)(conv->src_y + r) * (size_t)conv->src_stride_px) + (size_t)conv->src_x) *
      (size_t)conv->src_bpp;
    const size_t    dst_off = (size_t)r * (size_t)conv->dst_stride_px;
    const ra8_err_t rc =
      internal_convert_row(&conv->src[src_off], &conv->dst[dst_off], conv->width_px, conv->src_bpp);
    if (rc != k_ra8_ok) {
      return rc;
    }
  }
  return k_ra8_ok;
}

/** @brief Implementation of `ra8_drw_mve_is_hardware_enabled()` -- compile-time MVE probe. */
[[nodiscard]] bool ra8_drw_mve_is_hardware_enabled(void)
{
#if defined(__ARM_FEATURE_MVE) && (__ARM_FEATURE_MVE >= 1)
  return true;
#else
  return false;
#endif
}
