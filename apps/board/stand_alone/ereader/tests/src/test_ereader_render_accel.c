/**
 * @file test_ereader_render_accel.c
 * @brief Host unit tests for apps/board/stand_alone/ereader DRW + MVE render acceleration.
 *
 * @details
 * Verifies pixel-exact equivalence between the DRW + MVE accelerated ``ra8_gfx``
 * path and the pure software ``ra8_gfx`` reference across solid clears, filled
 * rectangles, axis-aligned lines, grayscale blits, RGB888/RGB565 blits, and
 * ARGB8888 fallback. Also verifies telemetry counter increments, clip handling,
 * null/error fail-closed checks, and transparent software fallback when DRW
 * returns an error.
 *
 * @copyright Copyright (c) 2026 Brighton Sikarskie
 * SPDX-License-Identifier: MIT
 * @since 0.1.0
 */

#include <stddef.h>
#include <stdint.h>
#include <string.h>

#include "er_render_accel.h"
#include "ra8_attributes.h"
#include "ra8_drw.h"
#include "ra8_err.h"
#include "ra8_gfx.h"
#include "ra8_gfx_accel.h"
#include "unity_minimal.h"

/** @enum t_accel_dims_t @brief Synthetic host framebuffer and image dimensions. */
typedef enum : uint16_t {
  k_t_fb_w  = 64U, /**< Host test framebuffer width, px.  */
  k_t_fb_h  = 48U, /**< Host test framebuffer height, px. */
  k_t_img_w = 19U, /**< Synthetic test image width, px.   */
  k_t_img_h = 13U, /**< Synthetic test image height, px.  */
} t_accel_dims_t;

/** @enum t_accel_color_t @brief Representative 24-bit RGB test colours. */
typedef enum : uint32_t {
  k_t_col_paper   = 0x00FFFFFFU, /**< Paper white background.         */
  k_t_col_bar     = 0x001A2530U, /**< Status bar dark slate.          */
  k_t_col_rule    = 0x00AAAAAAU, /**< Footer hairline rule gray.      */
  k_t_col_accent  = 0x002A52BEU, /**< Accent blue fill colour.        */
  k_t_col_outline = 0x00CC3311U, /**< Outline rect / diagonal colour. */
} t_accel_color_t;

/** @brief Deterministic host fake DRW backend context. */
typedef struct {
  uint16_t* fb;
  uint16_t  pitch_px;
  uint16_t  height_px;
  uint32_t  init_calls;
  uint32_t  fill_calls;
  uint32_t  deinit_calls;
  ra8_err_t init_err;
  ra8_err_t fill_err;
  bool      initialized;
} t_fake_drw_t;

[[gnu::aligned(4)]] static uint16_t s_fb_ref[(size_t)k_t_fb_w * (size_t)k_t_fb_h];
[[gnu::aligned(4)]] static uint16_t s_fb_hw[(size_t)k_t_fb_w * (size_t)k_t_fb_h];
static t_fake_drw_t                 s_fake_drw;

/** @brief Pack 0xAARRGGBB into RGB565 matching DRW hardware and ra8_gfx. */
RA8_INTERNAL static uint16_t internal_pack_rgb565(uint32_t argb)
{
  const uint16_t r = (uint16_t)(((argb >> 16U) & 0xFFU) >> 3U);
  const uint16_t g = (uint16_t)(((argb >> 8U) & 0xFFU) >> 2U);
  const uint16_t b = (uint16_t)((argb & 0xFFU) >> 3U);
  return (uint16_t)((r << 11U) | (g << 5U) | b);
}

RA8_INTERNAL static ra8_err_t fake_drw_init(const ra8_drw_config_t* cfg, uint16_t height_px)
{
  s_fake_drw.init_calls++;
  if (s_fake_drw.init_err != k_ra8_ok) {
    return s_fake_drw.init_err;
  }
  s_fake_drw.fb          = (uint16_t*)cfg->framebuffer_addr;
  s_fake_drw.pitch_px    = cfg->pitch_px;
  s_fake_drw.height_px   = height_px;
  s_fake_drw.initialized = true;
  return k_ra8_ok;
}

RA8_INTERNAL static ra8_err_t fake_drw_fill_rect(const ra8_drw_rect_t* rect)
{
  s_fake_drw.fill_calls++;
  if (s_fake_drw.fill_err != k_ra8_ok) {
    return s_fake_drw.fill_err;
  }
  if (!s_fake_drw.initialized || (s_fake_drw.fb == nullptr)) {
    return k_ra8_err_not_initialized;
  }
  const uint16_t px = internal_pack_rgb565(rect->color_argb8888);
  for (uint16_t r = 0U; r < rect->height_px; ++r) {
    const size_t row_off =
      ((size_t)(rect->y + (int16_t)r) * (size_t)s_fake_drw.pitch_px) + (size_t)rect->x;
    for (uint16_t c = 0U; c < rect->width_px; ++c) {
      s_fake_drw.fb[row_off + c] = px;
    }
  }
  return k_ra8_ok;
}

RA8_INTERNAL static ra8_err_t fake_drw_deinit(void)
{
  s_fake_drw.deinit_calls++;
  s_fake_drw.initialized = false;
  return k_ra8_ok;
}

static const er_render_drw_ops_t k_fake_ops = {
  .init      = fake_drw_init,
  .fill_rect = fake_drw_fill_rect,
  .deinit    = fake_drw_deinit,
};

RA8_INTERNAL static void reset_fixture(void)
{
  (void)memset(s_fb_ref, 0, sizeof(s_fb_ref));
  (void)memset(s_fb_hw, 0, sizeof(s_fb_hw));
  s_fake_drw = (t_fake_drw_t){};
}

/** @brief Render a deterministic scene containing fills, lines, and all blit formats. */
RA8_INTERNAL static void render_scene(void)
{
  static uint8_t  rgb888[(size_t)k_t_img_w * (size_t)k_t_img_h * 3U];
  static uint8_t  gray8[(size_t)k_t_img_w * (size_t)k_t_img_h];
  static uint16_t rgb565[(size_t)k_t_img_w * (size_t)k_t_img_h];
  static uint32_t argb8888[4U * 4U];

  for (size_t y = 0U; y < k_t_img_h; ++y) {
    for (size_t x = 0U; x < k_t_img_w; ++x) {
      const size_t  i       = (y * k_t_img_w) + x;
      const uint8_t rv      = (uint8_t)((x * 13U + y * 5U) & 0xFFU);
      const uint8_t gv      = (uint8_t)((y * 19U + 7U) & 0xFFU);
      const uint8_t bv      = (uint8_t)((x * 7U + y * 11U) & 0xFFU);
      rgb888[i * 3U]        = rv;
      rgb888[(i * 3U) + 1U] = gv;
      rgb888[(i * 3U) + 2U] = bv;
      gray8[i]              = (uint8_t)((x * 9U + y * 17U) & 0xFFU);
      rgb565[i] = internal_pack_rgb565(((uint32_t)rv << 16U) | ((uint32_t)gv << 8U) | bv);
    }
  }
  for (size_t i = 0U; i < 16U; ++i) {
    argb8888[i] = 0xFF000000UL | ((uint32_t)(i * 15U) << 16U) | ((uint32_t)(i * 7U) << 8U) |
                  (uint32_t)(255U - (i * 11U));
  }

  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_clear((uint32_t)k_t_col_paper));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_rect(0, 0, k_t_fb_w, 8, (uint32_t)k_t_col_bar, true));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_rect(2, 10, 12, 6, (uint32_t)k_t_col_outline, false));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_line(4, 42, 60, 42, (uint32_t)k_t_col_rule));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_line(60, 10, 60, 38, (uint32_t)k_t_col_accent));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_line(2, 12, 10, 20, (uint32_t)k_t_col_outline));

  /* Unclipped + partially clipped blits covering all 4 clip edges. */
  TEST_ASSERT_EQ(k_ra8_ok,
                 ra8_gfx_blit(rgb888, k_t_img_w, k_t_img_h, k_ra8_gfx_format_rgb888, 6, 12));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_blit_gray8(gray8, k_t_img_w, k_t_img_h, -4, 24));
  TEST_ASSERT_EQ(k_ra8_ok,
                 ra8_gfx_blit(rgb565, k_t_img_w, k_t_img_h, k_ra8_gfx_format_rgb565, 50, 30));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_blit(argb8888, 4U, 4U, k_ra8_gfx_format_argb8888, 30, 18));

  /* Clipped sub-rect clear + completely off-screen blit (no-op). */
  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_set_clip(20, 20, 16, 12));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_rect(14, 14, 30, 24, (uint32_t)k_t_col_accent, true));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_blit_gray8(gray8, k_t_img_w, k_t_img_h, 50, 50));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_reset_clip());
}

/** @test Accelerated scene matches pure software reference pixel-for-pixel and increments counters. */
RA8_INTERNAL static void test_pixel_exact_parity_and_counters(void)
{
  TEST_BEGIN("er_render_accel: pixel-exact parity vs software reference");
  reset_fixture();

  /* 1. Render pure software reference. */
  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_init(s_fb_ref, k_t_fb_w, k_t_fb_h, k_ra8_gfx_format_rgb565));
  render_scene();
  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_deinit());

  /* 2. Render identical scene with DRW + MVE accelerator active. */
  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_init(s_fb_hw, k_t_fb_w, k_t_fb_h, k_ra8_gfx_format_rgb565));
  er_render_accel_t           accel = {};
  const er_render_accel_cfg_t cfg   = {
    .fb_pixels    = s_fb_hw,
    .fb_width_px  = k_t_fb_w,
    .fb_height_px = k_t_fb_h,
    .fb_pitch_px  = k_t_fb_w,
    .ops          = &k_fake_ops,
  };
  TEST_ASSERT_EQ(k_ra8_ok, er_render_accel_init(&accel, &cfg));
  render_scene();

  /* Pixel-for-pixel comparison across the entire framebuffer. */
  TEST_ASSERT_EQ(0, memcmp(s_fb_ref, s_fb_hw, sizeof(s_fb_ref)));

  er_render_accel_stats_t stats = {};
  TEST_ASSERT_EQ(k_ra8_ok, er_render_accel_get_stats(&accel, &stats));
  TEST_ASSERT(stats.drw_active);
  TEST_ASSERT_EQ(false, stats.mve_hw_enabled);
  /* 5 fills: clear + statusbar + hline + vline + clipped rect. */
  TEST_ASSERT_EQ(5U, stats.drw_fills);
  TEST_ASSERT_EQ(5U, s_fake_drw.fill_calls);
  /* 3 MVE blits: rgb888 + clipped gray8 + clipped rgb565 (offscreen gray8 skips convert). */
  TEST_ASSERT_EQ(3U, stats.mve_blits);
  TEST_ASSERT(stats.mve_pixels > 0U);
  /* 1 software fallback: argb8888 blit declined cleanly to software path. */
  TEST_ASSERT_EQ(1U, stats.sw_fallbacks);

  TEST_ASSERT_EQ(k_ra8_ok, er_render_accel_deinit(&accel));
  TEST_ASSERT_EQ(1U, s_fake_drw.deinit_calls);
  TEST_ASSERT_EQ(k_ra8_ok, er_render_accel_get_stats(&accel, &stats));
  TEST_ASSERT(!stats.drw_active);

  /* After deinit, further draws stay purely software (fake DRW not called). */
  const uint32_t fills_before = s_fake_drw.fill_calls;
  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_clear(0U));
  TEST_ASSERT_EQ(fills_before, s_fake_drw.fill_calls);
  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_deinit());
  TEST_END("er_render_accel: pixel-exact parity vs software reference");
}

/** @test DRW fill error falls back transparently to software with identical pixels. */
RA8_INTERNAL static void test_drw_error_falls_back_to_software(void)
{
  TEST_BEGIN("er_render_accel: DRW error falls back transparently");
  reset_fixture();

  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_init(s_fb_ref, k_t_fb_w, k_t_fb_h, k_ra8_gfx_format_rgb565));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_clear((uint32_t)k_t_col_bar));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_deinit());

  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_init(s_fb_hw, k_t_fb_w, k_t_fb_h, k_ra8_gfx_format_rgb565));
  er_render_accel_t           accel = {};
  const er_render_accel_cfg_t cfg   = {
    .fb_pixels    = s_fb_hw,
    .fb_width_px  = k_t_fb_w,
    .fb_height_px = k_t_fb_h,
    .fb_pitch_px  = k_t_fb_w,
    .ops          = &k_fake_ops,
  };
  TEST_ASSERT_EQ(k_ra8_ok, er_render_accel_init(&accel, &cfg));
  s_fake_drw.fill_err = k_ra8_err_hw_timeout;

  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_clear((uint32_t)k_t_col_bar));
  TEST_ASSERT_EQ(0, memcmp(s_fb_ref, s_fb_hw, sizeof(s_fb_ref)));

  er_render_accel_stats_t stats = {};
  TEST_ASSERT_EQ(k_ra8_ok, er_render_accel_get_stats(&accel, &stats));
  TEST_ASSERT_EQ(0U, stats.drw_fills);
  TEST_ASSERT_EQ(1U, stats.sw_fallbacks);

  TEST_ASSERT_EQ(k_ra8_ok, er_render_accel_deinit(&accel));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_deinit());
  TEST_END("er_render_accel: DRW error falls back transparently");
}

/**
 * @test Null, invalid geometry, alignment, double-init, and init-failure fail-closed checks.
 *
 * @par MC/DC:
 * Covers compound validation decisions in `internal_validate_cfg` and
 * `er_render_accel_init`: each null pointer, dimension bound, pitch bound,
 * alignment mask, and backend/gfx init failure independently triggers rejection.
 */
RA8_INTERNAL static void test_validation_and_fail_closed(void)
{
  TEST_BEGIN("er_render_accel: validation and fail-closed guards");
  reset_fixture();
  er_render_accel_t       accel = {};
  er_render_accel_stats_t stats = {};

  TEST_ASSERT_EQ(k_ra8_err_null_ptr, er_render_accel_init(nullptr, nullptr));
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, er_render_accel_init(&accel, nullptr));
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, er_render_accel_deinit(nullptr));
  TEST_ASSERT_EQ(k_ra8_err_not_initialized, er_render_accel_deinit(&accel));
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, er_render_accel_get_stats(nullptr, &stats));
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, er_render_accel_get_stats(&accel, nullptr));

  er_render_accel_cfg_t cfg = {
    .fb_pixels    = s_fb_hw,
    .fb_width_px  = k_t_fb_w,
    .fb_height_px = k_t_fb_h,
    .fb_pitch_px  = k_t_fb_w,
    .ops          = &k_fake_ops,
  };

  /* Missing fb_pixels / ops / individual op pointers. */
  cfg.fb_pixels = nullptr;
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, er_render_accel_init(&accel, &cfg));
  cfg.fb_pixels = s_fb_hw;

  cfg.ops = nullptr;
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, er_render_accel_init(&accel, &cfg));

  er_render_drw_ops_t bad_ops = k_fake_ops;
  bad_ops.init                = nullptr;
  cfg.ops                     = &bad_ops;
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, er_render_accel_init(&accel, &cfg));
  bad_ops.init      = fake_drw_init;
  bad_ops.fill_rect = nullptr;
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, er_render_accel_init(&accel, &cfg));
  bad_ops.fill_rect = fake_drw_fill_rect;
  bad_ops.deinit    = nullptr;
  TEST_ASSERT_EQ(k_ra8_err_null_ptr, er_render_accel_init(&accel, &cfg));
  cfg.ops = &k_fake_ops;

  /* Invalid dimensions, pitch, and 4-byte alignment. */
  cfg.fb_width_px = 0U;
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg, er_render_accel_init(&accel, &cfg));
  cfg.fb_width_px  = k_t_fb_w;
  cfg.fb_height_px = 0U;
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg, er_render_accel_init(&accel, &cfg));
  cfg.fb_height_px = k_t_fb_h;
  cfg.fb_pitch_px  = (uint16_t)(k_t_fb_w - 1U);
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg, er_render_accel_init(&accel, &cfg));
  cfg.fb_pitch_px = k_t_fb_w;
  cfg.fb_pixels   = &s_fb_hw[1];
  TEST_ASSERT_EQ(k_ra8_err_invalid_arg, er_render_accel_init(&accel, &cfg));
  cfg.fb_pixels = s_fb_hw;

  /* Init when ra8_gfx is not initialized rolls back DRW cleanly. */
  TEST_ASSERT_EQ(k_ra8_err_not_initialized, er_render_accel_init(&accel, &cfg));
  TEST_ASSERT_EQ(1U, s_fake_drw.deinit_calls);
  TEST_ASSERT(!accel.initialized);

  /* Backend init failure leaves accelerator inactive. */
  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_init(s_fb_hw, k_t_fb_w, k_t_fb_h, k_ra8_gfx_format_rgb565));
  s_fake_drw.init_err = k_ra8_err_hw_init_failed;
  TEST_ASSERT_EQ(k_ra8_err_hw_init_failed, er_render_accel_init(&accel, &cfg));
  TEST_ASSERT(!accel.initialized);
  s_fake_drw.init_err = k_ra8_ok;

  /* Double init rejected with k_ra8_err_busy. */
  TEST_ASSERT_EQ(k_ra8_ok, er_render_accel_init(&accel, &cfg));
  TEST_ASSERT_EQ(k_ra8_err_busy, er_render_accel_init(&accel, &cfg));
  TEST_ASSERT_EQ(k_ra8_ok, er_render_accel_deinit(&accel));
  TEST_ASSERT_EQ(k_ra8_ok, ra8_gfx_deinit());
  TEST_END("er_render_accel: validation and fail-closed guards");
}

int main(void)
{
  test_pixel_exact_parity_and_counters();
  test_drw_error_falls_back_to_software();
  test_validation_and_fail_closed();
  return 0;
}
