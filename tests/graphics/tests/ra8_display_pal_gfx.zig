// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_display_pal_gfx`.

const std = @import("std");
const c = @import("graphics_api");
const fw_core = @import("fw_core");

const pg_fb_align: usize = 64;
const pg_lcd_w: u16 = 64;
const pg_lcd_h: u16 = 32;
const pg_lcd_pixels: usize = @as(usize, pg_lcd_w) * @as(usize, pg_lcd_h);
const pg_surf_w: u16 = 4;
const pg_surf_h: u16 = 3;
const pg_rgb565_bpp: u32 = 2;
const pg_rgb888_bpp: u32 = 3;
const pg_row_pad: u32 = 4;
const pg_canary: u8 = 0x5A;
const pg_white_xrgb: u32 = 0x00FFFFFF;
const pg_rgb565_max: u16 = 0xFFFF;
const pg_bad_pixfmt: u8 = 99;
const pg_bad_stride: u32 = 2;
const pg_rect_w: i32 = 4;
const pg_rect_h: i32 = 2;

const pg_rgb565_sby: u32 = (@as(u32, pg_surf_w) * pg_rgb565_bpp) + pg_row_pad;
const pg_rgb888_sby: u32 = (@as(u32, pg_surf_w) * pg_rgb888_bpp) + pg_row_pad;

var lcd_fb: [pg_lcd_pixels]u16 align(pg_fb_align) = @splat(0);
var raw_fb: [pg_rgb888_sby * pg_surf_h]u8 = @splat(0);

fn resetHostWorld() !void {
    _ = c.fw_gfx_deinit();
    c.ra8_fake_mmap_reset();
    c.ra8_fake_mmio_reset();
    fw_core.pin_validator.reset();
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.ra8_mstp_init());
}

// MC/DC: `if ((fb == nullptr) || (fb->pixels == nullptr))` (2 conditions).
test "display_bind_gfx MC/DC: rejects null descriptor and null pixels" {
    try resetHostWorld();

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_null_ptr), c.display_bind_gfx(null));

    const null_pixels = c.DisplayFb{
        .pixels = null,
        .width_px = pg_surf_w,
        .height_px = pg_surf_h,
        .stride_bytes = pg_rgb565_sby,
        .pixfmt = c.k_display_pixfmt_rgb565,
    };
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_null_ptr), c.display_bind_gfx(&null_pixels));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_not_initialized), c.fw_gfx_pixel(0, 0, pg_white_xrgb));
}

test "display_bind_gfx translates RGB565 stride and fw_gfx_deinit unbinds" {
    try resetHostWorld();
    defer _ = c.fw_gfx_deinit();
    raw_fb = @splat(pg_canary);

    const fb = c.DisplayFb{
        .pixels = &raw_fb,
        .width_px = pg_surf_w,
        .height_px = pg_surf_h,
        .stride_bytes = pg_rgb565_sby,
        .pixfmt = c.k_display_pixfmt_rgb565,
    };
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.display_bind_gfx(&fb));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.fw_gfx_clear(0));

    const active_row_bytes: u32 = @as(u32, pg_surf_w) * pg_rgb565_bpp;
    for (0..pg_surf_h) |row| {
        const row_pad_off = (@as(u32, @intCast(row)) * pg_rgb565_sby) + active_row_bytes;
        for (0..pg_row_pad) |pad| {
            try std.testing.expectEqual(pg_canary, raw_fb[row_pad_off + pad]);
        }
    }

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.fw_gfx_pixel(2, 1, pg_white_xrgb));
    const px_off: u32 = (1 * pg_rgb565_sby) + (2 * pg_rgb565_bpp);
    try std.testing.expectEqual(@as(u8, 0xFF), raw_fb[px_off]);
    try std.testing.expectEqual(@as(u8, 0xFF), raw_fb[px_off + 1]);
    try std.testing.expectEqual(@as(u8, 0x00), raw_fb[px_off - 1]);
    try std.testing.expectEqual(@as(u8, 0x00), raw_fb[px_off + 2]);

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.fw_gfx_deinit());
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_not_initialized), c.fw_gfx_pixel(0, 0, pg_white_xrgb));
}

test "display_bind_gfx translates RGB888 format and 3-bpp layout" {
    try resetHostWorld();
    defer _ = c.fw_gfx_deinit();
    raw_fb = @splat(pg_canary);

    const fb = c.DisplayFb{
        .pixels = &raw_fb,
        .width_px = pg_surf_w,
        .height_px = pg_surf_h,
        .stride_bytes = pg_rgb888_sby,
        .pixfmt = c.k_display_pixfmt_rgb888,
    };
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.display_bind_gfx(&fb));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.fw_gfx_clear(0));

    const active_row_bytes: u32 = @as(u32, pg_surf_w) * pg_rgb888_bpp;
    for (0..pg_row_pad) |pad| {
        try std.testing.expectEqual(pg_canary, raw_fb[active_row_bytes + pad]);
    }

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.fw_gfx_pixel(1, 0, pg_white_xrgb));
    try std.testing.expectEqual(@as(u8, 0x00), raw_fb[2]);
    try std.testing.expectEqual(@as(u8, 0xFF), raw_fb[3]);
    try std.testing.expectEqual(@as(u8, 0xFF), raw_fb[4]);
    try std.testing.expectEqual(@as(u8, 0xFF), raw_fb[5]);
    try std.testing.expectEqual(@as(u8, 0x00), raw_fb[6]);

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.fw_gfx_deinit());
}

test "display_bind_gfx rejects grey4, grey1, invalid pixfmt, and bad geometry" {
    try resetHostWorld();

    var fb = c.DisplayFb{
        .pixels = &raw_fb,
        .width_px = pg_surf_w,
        .height_px = pg_surf_h,
        .stride_bytes = pg_rgb565_sby,
        .pixfmt = c.k_display_pixfmt_grey4,
    };
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_not_supported), c.display_bind_gfx(&fb));

    fb.pixfmt = c.k_display_pixfmt_grey1;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_not_supported), c.display_bind_gfx(&fb));

    fb.pixfmt = pg_bad_pixfmt;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_invalid_arg), c.display_bind_gfx(&fb));

    fb.pixfmt = c.k_display_pixfmt_rgb565;
    fb.width_px = 0;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_invalid_arg), c.display_bind_gfx(&fb));

    fb.width_px = pg_surf_w;
    fb.stride_bytes = pg_bad_stride;
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_invalid_arg), c.display_bind_gfx(&fb));

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_not_initialized), c.fw_gfx_pixel(0, 0, pg_white_xrgb));
}

test "LCD PAL bind -> get_framebuffer -> display_bind_gfx -> draw -> deinit" {
    try resetHostWorld();
    defer _ = c.fw_gfx_deinit();
    @memset(std.mem.sliceAsBytes(&lcd_fb), pg_canary);

    var disp: ?*c.DisplayHandle = null;
    const fb_cfg = c.DisplayFbCfg{
        .pixels = &lcd_fb,
        .bytes = @sizeOf(@TypeOf(lcd_fb)),
        .width_px = pg_lcd_w,
        .height_px = pg_lcd_h,
        .pixfmt = c.k_display_pixfmt_rgb565,
    };
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.display_pal_bind_glcdc(&disp, &fb_cfg, &c.s_ra8_panel_ek_ra8d2_timing));
    defer if (disp) |d| {
        _ = c.display_deinit(d);
    };

    var fb: c.DisplayFb = .{};
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.display_get_framebuffer(disp, &fb));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.display_bind_gfx(&fb));

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.fw_gfx_clear(0));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.fw_gfx_rect(0, 0, pg_rect_w, pg_rect_h, pg_white_xrgb, true));
    try std.testing.expectEqual(pg_rgb565_max, lcd_fb[0]);
    try std.testing.expectEqual(pg_rgb565_max, lcd_fb[@as(usize, pg_lcd_w) + @as(usize, @intCast(pg_rect_w - 1))]);
    try std.testing.expectEqual(@as(u16, 0), lcd_fb[(@as(usize, @intCast(pg_rect_h)) * pg_lcd_w) + @as(usize, @intCast(pg_rect_w))]);

    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.display_flush(disp, c.display_full_rect(disp), c.k_display_refresh_quality));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.fw_gfx_deinit());
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_err_not_initialized), c.fw_gfx_clear(0));
    try std.testing.expectEqual(@as(c.Ra8Err, c.k_ra8_ok), c.display_deinit(disp));
    disp = null;
}
