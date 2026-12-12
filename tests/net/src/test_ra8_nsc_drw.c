/**
 * @file test_ra8_nsc_drw.c
 * @brief Unit tests for libs/ra8_nsc/src/ra8_nsc_drw.c
 *
 * @details Exercises DRW NSC veneer lifecycle, surface validation, bounds
 *          enforcement, register programming, and deinit teardown against
 *          host fake MMIO.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */

#include <stdint.h>

#include "ra8_attributes.h"
#include "ra8_drw.h"
#include "ra8_drw_regs.h"
#include "ra8_err.h"
#include "ra8_fake_mmap.h"
#include "ra8_mstp.h"
#include "ra8_nsc_drw.h"
#include "unity_minimal.h"

/** @enum t_nsc_drw_dims_t @brief Synthetic framebuffer geometry for DRW NSC tests. */
typedef enum : uint16_t {
  k_t_drw_w = 64U, /**< Test surface width in pixels.  */
  k_t_drw_h = 32U, /**< Test surface height in pixels. */
} t_nsc_drw_dims_t;

[[gnu::aligned(4)]] static uint16_t s_nsc_fb[(size_t)k_t_drw_w * (size_t)k_t_drw_h];

RA8_INTERNAL static void internal_prep(void)
{
  ra8_fake_mmap_reset();
  (void)ra8_mstp_init();
}

/** @test Init validates pointers/geometry/formats and fill_rect programs DRW registers. */
RA8_INTERNAL static void internal_test_init_fill_deinit(void)
{
  TEST_BEGIN("ra8_nsc_drw: init, fill_rect, and deinit");
  internal_prep();

  const ra8_drw_rect_t valid_rect = {
    .x              = 4,
    .y              = 2,
    .width_px       = 16U,
    .height_px      = 8U,
    .color_argb8888 = 0xFF1A2530UL,
  };
  TEST_ASSERT_EQ(k_ra8_err_not_initialized, ra8_nsc_drw_fill_rect(&valid_rect));
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, ra8_nsc_drw_fill_rect(nullptr));
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, ra8_nsc_drw_init(nullptr, k_t_drw_h));

  ra8_drw_config_t cfg = {
    .framebuffer_addr       = 0U,
    .pitch_px               = k_t_drw_w,
    .format                 = k_ra8_drw_writefmt_rgb565,
    .enable_caches          = false,
    .enable_buffered_writes = false,
  };
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, ra8_nsc_drw_init(&cfg, k_t_drw_h));

  cfg.framebuffer_addr = (uintptr_t)&s_nsc_fb[1];
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg, ra8_nsc_drw_init(&cfg, k_t_drw_h));

  cfg.framebuffer_addr = (uintptr_t)s_nsc_fb;
  cfg.pitch_px         = 0U;
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg, ra8_nsc_drw_init(&cfg, k_t_drw_h));
  cfg.pitch_px = k_t_drw_w;
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg, ra8_nsc_drw_init(&cfg, 0U));

  cfg.format = (ra8_drw_writeformat_t)0xFFU;
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg, ra8_nsc_drw_init(&cfg, k_t_drw_h));

  /* Valid init + full-width and partial-width solid fills. */
  cfg.format = k_ra8_drw_writefmt_rgb565;
  TEST_ASSERT_EQ(k_ra8_ok, ra8_nsc_drw_init(&cfg, k_t_drw_h));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_nsc_drw_fill_rect(&valid_rect));
  TEST_ASSERT_EQ(valid_rect.color_argb8888, *ra8_drw_reg32(k_ra8_drw_off_color1));
  TEST_ASSERT_EQ(((uint32_t)valid_rect.height_px << k_ra8_drw_size_height_pos) |
                   (uint32_t)valid_rect.width_px,
                 *ra8_drw_reg32(k_ra8_drw_off_size));

  const ra8_drw_rect_t full_rect = {
    .x              = 0,
    .y              = 0,
    .width_px       = k_t_drw_w,
    .height_px      = k_t_drw_h,
    .color_argb8888 = 0xFFFFFFFFUL,
  };
  TEST_ASSERT_EQ(k_ra8_ok, ra8_nsc_drw_fill_rect(&full_rect));

  /* Out-of-bounds rectangles rejected before touching DRW. */
  ra8_drw_rect_t bad = valid_rect;
  bad.x              = -1;
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg, ra8_nsc_drw_fill_rect(&bad));
  bad   = valid_rect;
  bad.y = -1;
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg, ra8_nsc_drw_fill_rect(&bad));
  bad          = valid_rect;
  bad.width_px = 0U;
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg, ra8_nsc_drw_fill_rect(&bad));
  bad          = valid_rect;
  bad.x        = (int16_t)(k_t_drw_w - 4U);
  bad.width_px = 8U;
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg, ra8_nsc_drw_fill_rect(&bad));
  bad           = valid_rect;
  bad.y         = (int16_t)(k_t_drw_h - 4U);
  bad.height_px = 8U;
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg, ra8_nsc_drw_fill_rect(&bad));

  TEST_ASSERT_EQ(k_ra8_ok, ra8_nsc_drw_deinit());
  TEST_ASSERT_EQ(k_ra8_err_not_initialized, ra8_nsc_drw_fill_rect(&valid_rect));
  TEST_END("ra8_nsc_drw: init, fill_rect, and deinit");
}

int main(void)
{
  internal_test_init_fill_deinit();
  return 0;
}
