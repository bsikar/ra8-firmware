// SPDX-License-Identifier: MIT
// Copyright (c) 2026 Brighton Sikarskie

//! Unit tests for `ra8_display_pal_gfx`.

const std = @import("std");
const fw_core = @import("fw_core");
const display_pal = @import("ra8_display_pal");
const fw_gfx = @import("fw_gfx");
const hal = @import("ra8_hal");
const mocks = @import("ra8_test_mocks");
const fw_err = fw_core.err;

const panel_ek_ra8d2_timing: display_pal.lcd.GlcdcTiming = .{
    .h_active = 1024,
    .h_front = 160,
    .h_back = 160,
    .h_sync = 4,
    .v_active = 600,
    .v_front = 12,
    .v_back = 23,
    .v_sync = 3,
};

fn displayBindGfx(fb: ?*const display_pal.Fb) fw_err.Err {
    const info = fb orelse return fw_err.null_ptr;
    if (info.pixels == null) return fw_err.null_ptr;
    const gfx_fmt: u8 = switch (info.pixfmt) {
        display_pal.core.pixfmt_rgb565 => @backingInt(fw_gfx.PixelFormat.rgb565),
        display_pal.core.pixfmt_rgb888 => @backingInt(fw_gfx.PixelFormat.rgb888),
        display_pal.core.pixfmt_grey4, display_pal.core.pixfmt_grey1 => return fw_err.not_supported,
        else => return fw_err.invalid_arg,
    };
    const surface: fw_gfx.BindSurface = .{
        .pixels = info.pixels,
        .w = info.width_px,
        .h = info.height_px,
        .stride_bytes = info.stride_bytes,
        .fmt = gfx_fmt,
    };
    return fw_gfx.abi.fw_gfx_init_surface(&surface);
}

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
    _ = fw_gfx.abi.fw_gfx_deinit();
    mocks.ra8_fake_mmap_reset();
    mocks.ra8_fake_mmio_reset();
    fw_core.pin_validator.reset();
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), hal.abi.ra8_mstp_init());
}

// MC/DC: `if ((fb == nullptr) || (fb->pixels == nullptr))` (2 conditions).
test "display_bind_gfx MC/DC: rejects null descriptor and null pixels" {
    try resetHostWorld();

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), displayBindGfx(null));

    const null_pixels = display_pal.Fb{
        .pixels = null,
        .width_px = pg_surf_w,
        .height_px = pg_surf_h,
        .stride_bytes = pg_rgb565_sby,
        .pixfmt = display_pal.core.pixfmt_rgb565,
    };
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.null_ptr), displayBindGfx(&null_pixels));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.not_initialized), fw_gfx.abi.fw_gfx_pixel(0, 0, pg_white_xrgb));
}

test "display_bind_gfx translates RGB565 stride and fw_gfx_deinit unbinds" {
    try resetHostWorld();
    defer _ = fw_gfx.abi.fw_gfx_deinit();
    raw_fb = @splat(pg_canary);

    const fb = display_pal.Fb{
        .pixels = &raw_fb,
        .width_px = pg_surf_w,
        .height_px = pg_surf_h,
        .stride_bytes = pg_rgb565_sby,
        .pixfmt = display_pal.core.pixfmt_rgb565,
    };
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), displayBindGfx(&fb));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), fw_gfx.abi.fw_gfx_clear(0));

    const active_row_bytes: u32 = @as(u32, pg_surf_w) * pg_rgb565_bpp;
    for (0..pg_surf_h) |row| {
        const row_pad_off = (@as(u32, @intCast(row)) * pg_rgb565_sby) + active_row_bytes;
        for (0..pg_row_pad) |pad| {
            try std.testing.expectEqual(pg_canary, raw_fb[row_pad_off + pad]);
        }
    }

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), fw_gfx.abi.fw_gfx_pixel(2, 1, pg_white_xrgb));
    const px_off: u32 = (1 * pg_rgb565_sby) + (2 * pg_rgb565_bpp);
    try std.testing.expectEqual(@as(u8, 0xFF), raw_fb[px_off]);
    try std.testing.expectEqual(@as(u8, 0xFF), raw_fb[px_off + 1]);
    try std.testing.expectEqual(@as(u8, 0x00), raw_fb[px_off - 1]);
    try std.testing.expectEqual(@as(u8, 0x00), raw_fb[px_off + 2]);

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), fw_gfx.abi.fw_gfx_deinit());
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.not_initialized), fw_gfx.abi.fw_gfx_pixel(0, 0, pg_white_xrgb));
}

test "display_bind_gfx translates RGB888 format and 3-bpp layout" {
    try resetHostWorld();
    defer _ = fw_gfx.abi.fw_gfx_deinit();
    raw_fb = @splat(pg_canary);

    const fb = display_pal.Fb{
        .pixels = &raw_fb,
        .width_px = pg_surf_w,
        .height_px = pg_surf_h,
        .stride_bytes = pg_rgb888_sby,
        .pixfmt = display_pal.core.pixfmt_rgb888,
    };
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), displayBindGfx(&fb));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), fw_gfx.abi.fw_gfx_clear(0));

    const active_row_bytes: u32 = @as(u32, pg_surf_w) * pg_rgb888_bpp;
    for (0..pg_row_pad) |pad| {
        try std.testing.expectEqual(pg_canary, raw_fb[active_row_bytes + pad]);
    }

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), fw_gfx.abi.fw_gfx_pixel(1, 0, pg_white_xrgb));
    try std.testing.expectEqual(@as(u8, 0x00), raw_fb[2]);
    try std.testing.expectEqual(@as(u8, 0xFF), raw_fb[3]);
    try std.testing.expectEqual(@as(u8, 0xFF), raw_fb[4]);
    try std.testing.expectEqual(@as(u8, 0xFF), raw_fb[5]);
    try std.testing.expectEqual(@as(u8, 0x00), raw_fb[6]);

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), fw_gfx.abi.fw_gfx_deinit());
}

test "display_bind_gfx rejects grey4, grey1, invalid pixfmt, and bad geometry" {
    try resetHostWorld();

    var fb = display_pal.Fb{
        .pixels = &raw_fb,
        .width_px = pg_surf_w,
        .height_px = pg_surf_h,
        .stride_bytes = pg_rgb565_sby,
        .pixfmt = display_pal.core.pixfmt_grey4,
    };
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.not_supported), displayBindGfx(&fb));

    fb.pixfmt = display_pal.core.pixfmt_grey1;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.not_supported), displayBindGfx(&fb));

    fb.pixfmt = pg_bad_pixfmt;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), displayBindGfx(&fb));

    fb.pixfmt = display_pal.core.pixfmt_rgb565;
    fb.width_px = 0;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), displayBindGfx(&fb));

    fb.width_px = pg_surf_w;
    fb.stride_bytes = pg_bad_stride;
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.invalid_arg), displayBindGfx(&fb));

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.not_initialized), fw_gfx.abi.fw_gfx_pixel(0, 0, pg_white_xrgb));
}

test "LCD PAL bind -> get_framebuffer -> display_bind_gfx -> draw -> deinit" {
    try resetHostWorld();
    defer _ = fw_gfx.abi.fw_gfx_deinit();
    @memset(std.mem.sliceAsBytes(&lcd_fb), pg_canary);

    var disp: ?*display_pal.Handle = null;
    const fb_cfg = display_pal.lcd.FbCfg{
        .pixels = &lcd_fb,
        .bytes = @sizeOf(@TypeOf(lcd_fb)),
        .width_px = pg_lcd_w,
        .height_px = pg_lcd_h,
        .pixfmt = display_pal.core.pixfmt_rgb565,
    };
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_pal_bind_glcdc(&disp, &fb_cfg, &panel_ek_ra8d2_timing));
    defer if (disp) |d| {
        _ = display_pal.display_deinit(d);
    };

    var fb: display_pal.Fb = .{};
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_get_framebuffer(disp, &fb));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), displayBindGfx(&fb));

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), fw_gfx.abi.fw_gfx_clear(0));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), fw_gfx.abi.fw_gfx_rect(0, 0, pg_rect_w, pg_rect_h, pg_white_xrgb, true));
    try std.testing.expectEqual(pg_rgb565_max, lcd_fb[0]);
    try std.testing.expectEqual(pg_rgb565_max, lcd_fb[@as(usize, pg_lcd_w) + @as(usize, @intCast(pg_rect_w - 1))]);
    try std.testing.expectEqual(@as(u16, 0), lcd_fb[(@as(usize, @intCast(pg_rect_h)) * pg_lcd_w) + @as(usize, @intCast(pg_rect_w))]);

    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_flush(disp, display_pal.display_full_rect(disp), display_pal.core.refresh_quality));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), fw_gfx.abi.fw_gfx_deinit());
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.not_initialized), fw_gfx.abi.fw_gfx_clear(0));
    try std.testing.expectEqual(@as(fw_err.Err, fw_err.ok), display_pal.display_deinit(disp));
    disp = null;
}
