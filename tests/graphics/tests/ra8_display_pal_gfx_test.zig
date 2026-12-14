// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Zig port of `tests/graphics/src/test_ra8_display_pal_gfx.c`.

const std = @import("std");
const c = @import("c");
const ra8_core = @import("ra8_core");

const k_pg_fb_align: usize = 64;
const k_pg_lcd_w: u16 = 64;
const k_pg_lcd_h: u16 = 32;
const k_pg_lcd_pixels: usize = @as(usize, k_pg_lcd_w) * @as(usize, k_pg_lcd_h);
const k_pg_surf_w: u16 = 4;
const k_pg_surf_h: u16 = 3;
const k_pg_rgb565_bpp: u32 = 2;
const k_pg_rgb888_bpp: u32 = 3;
const k_pg_row_pad: u32 = 4;
const k_pg_canary: u8 = 0x5A;
const k_pg_white_xrgb: u32 = 0x00FFFFFF;
const k_pg_rgb565_max: u16 = 0xFFFF;
const k_pg_bad_pixfmt: u8 = 99;
const k_pg_bad_stride: u32 = 2;
const k_pg_rect_w: i32 = 4;
const k_pg_rect_h: i32 = 2;

const k_pg_rgb565_sby: u32 = (@as(u32, k_pg_surf_w) * k_pg_rgb565_bpp) + k_pg_row_pad;
const k_pg_rgb888_sby: u32 = (@as(u32, k_pg_surf_w) * k_pg_rgb888_bpp) + k_pg_row_pad;

var s_lcd_fb: [k_pg_lcd_pixels]u16 align(k_pg_fb_align) = @splat(0);
var s_raw_fb: [k_pg_rgb888_sby * k_pg_surf_h]u8 = @splat(0);

fn resetHostWorld() !void {
    _ = c.ra8_gfx_deinit();
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    ra8_core.pin_validator.reset();
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_mstp_init());
}

// MC/DC: `if ((fb == nullptr) || (fb->pixels == nullptr))` (2 conditions).
test "display_bind_gfx MC/DC: rejects null descriptor and null pixels" {
    try resetHostWorld();

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.display_bind_gfx(null));

    const null_pixels = c.display_fb_t{
        .pixels = null,
        .width_px = k_pg_surf_w,
        .height_px = k_pg_surf_h,
        .stride_bytes = k_pg_rgb565_sby,
        .pixfmt = c.k_display_pixfmt_rgb565,
    };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_null_ptr), c.display_bind_gfx(&null_pixels));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.ra8_gfx_pixel(0, 0, k_pg_white_xrgb));
}

test "display_bind_gfx translates RGB565 stride and ra8_gfx_deinit unbinds" {
    try resetHostWorld();
    defer _ = c.ra8_gfx_deinit();
    s_raw_fb = @splat(k_pg_canary);

    const fb = c.display_fb_t{
        .pixels = &s_raw_fb,
        .width_px = k_pg_surf_w,
        .height_px = k_pg_surf_h,
        .stride_bytes = k_pg_rgb565_sby,
        .pixfmt = c.k_display_pixfmt_rgb565,
    };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_bind_gfx(&fb));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_clear(0));

    const active_row_bytes: u32 = @as(u32, k_pg_surf_w) * k_pg_rgb565_bpp;
    for (0..k_pg_surf_h) |row| {
        const row_pad_off = (@as(u32, @intCast(row)) * k_pg_rgb565_sby) + active_row_bytes;
        for (0..k_pg_row_pad) |pad| {
            try std.testing.expectEqual(k_pg_canary, s_raw_fb[row_pad_off + pad]);
        }
    }

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_pixel(2, 1, k_pg_white_xrgb));
    const px_off: u32 = (1 * k_pg_rgb565_sby) + (2 * k_pg_rgb565_bpp);
    try std.testing.expectEqual(@as(u8, 0xFF), s_raw_fb[px_off]);
    try std.testing.expectEqual(@as(u8, 0xFF), s_raw_fb[px_off + 1]);
    try std.testing.expectEqual(@as(u8, 0x00), s_raw_fb[px_off - 1]);
    try std.testing.expectEqual(@as(u8, 0x00), s_raw_fb[px_off + 2]);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_deinit());
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.ra8_gfx_pixel(0, 0, k_pg_white_xrgb));
}

test "display_bind_gfx translates RGB888 format and 3-bpp layout" {
    try resetHostWorld();
    defer _ = c.ra8_gfx_deinit();
    s_raw_fb = @splat(k_pg_canary);

    const fb = c.display_fb_t{
        .pixels = &s_raw_fb,
        .width_px = k_pg_surf_w,
        .height_px = k_pg_surf_h,
        .stride_bytes = k_pg_rgb888_sby,
        .pixfmt = c.k_display_pixfmt_rgb888,
    };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_bind_gfx(&fb));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_clear(0));

    const active_row_bytes: u32 = @as(u32, k_pg_surf_w) * k_pg_rgb888_bpp;
    for (0..k_pg_row_pad) |pad| {
        try std.testing.expectEqual(k_pg_canary, s_raw_fb[active_row_bytes + pad]);
    }

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_pixel(1, 0, k_pg_white_xrgb));
    try std.testing.expectEqual(@as(u8, 0x00), s_raw_fb[2]);
    try std.testing.expectEqual(@as(u8, 0xFF), s_raw_fb[3]);
    try std.testing.expectEqual(@as(u8, 0xFF), s_raw_fb[4]);
    try std.testing.expectEqual(@as(u8, 0xFF), s_raw_fb[5]);
    try std.testing.expectEqual(@as(u8, 0x00), s_raw_fb[6]);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_deinit());
}

test "display_bind_gfx rejects grey4, grey1, invalid pixfmt, and bad geometry" {
    try resetHostWorld();

    var fb = c.display_fb_t{
        .pixels = &s_raw_fb,
        .width_px = k_pg_surf_w,
        .height_px = k_pg_surf_h,
        .stride_bytes = k_pg_rgb565_sby,
        .pixfmt = c.k_display_pixfmt_grey4,
    };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_supported), c.display_bind_gfx(&fb));

    fb.pixfmt = c.k_display_pixfmt_grey1;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_supported), c.display_bind_gfx(&fb));

    fb.pixfmt = k_pg_bad_pixfmt;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.display_bind_gfx(&fb));

    fb.pixfmt = c.k_display_pixfmt_rgb565;
    fb.width_px = 0;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.display_bind_gfx(&fb));

    fb.width_px = k_pg_surf_w;
    fb.stride_bytes = k_pg_bad_stride;
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_invalid_arg), c.display_bind_gfx(&fb));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.ra8_gfx_pixel(0, 0, k_pg_white_xrgb));
}

test "LCD PAL bind -> get_framebuffer -> display_bind_gfx -> draw -> deinit" {
    try resetHostWorld();
    defer _ = c.ra8_gfx_deinit();
    @memset(std.mem.sliceAsBytes(&s_lcd_fb), k_pg_canary);

    var disp: ?*c.display_handle_t = null;
    const fb_cfg = c.display_fb_cfg_t{
        .pixels = &s_lcd_fb,
        .bytes = @sizeOf(@TypeOf(s_lcd_fb)),
        .width_px = k_pg_lcd_w,
        .height_px = k_pg_lcd_h,
        .pixfmt = c.k_display_pixfmt_rgb565,
    };
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_pal_bind_glcdc(&disp, &fb_cfg, &c.s_ra8_panel_ek_ra8d2_timing));
    defer if (disp) |d| {
        _ = c.display_deinit(d);
    };

    var fb: c.display_fb_t = .{};
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_get_framebuffer(disp, &fb));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_bind_gfx(&fb));

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_clear(0));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_rect(0, 0, k_pg_rect_w, k_pg_rect_h, k_pg_white_xrgb, true));
    try std.testing.expectEqual(k_pg_rgb565_max, s_lcd_fb[0]);
    try std.testing.expectEqual(k_pg_rgb565_max, s_lcd_fb[@as(usize, k_pg_lcd_w) + @as(usize, @intCast(k_pg_rect_w - 1))]);
    try std.testing.expectEqual(@as(u16, 0), s_lcd_fb[(@as(usize, @intCast(k_pg_rect_h)) * k_pg_lcd_w) + @as(usize, @intCast(k_pg_rect_w))]);

    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_flush(disp, c.display_full_rect(disp), c.k_display_refresh_quality));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.ra8_gfx_deinit());
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_err_not_initialized), c.ra8_gfx_clear(0));
    try std.testing.expectEqual(@as(c.ra8_err_t, c.k_ra8_ok), c.display_deinit(disp));
    disp = null;
}
