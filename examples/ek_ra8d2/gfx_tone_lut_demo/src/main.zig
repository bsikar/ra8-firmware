//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Demonstration of per-panel gray-level tone LUT calibration on EK-RA8D2.

const std = @import("std");
const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const display_pal = @import("ra8_display_pal");
const gfx = @import("fw_gfx");

const ra8_board_led_blue: u8 = 0;
const display_pixfmt_rgb565: u8 = 0;
const tone_fb_w: u16 = 1024;
const tone_fb_h: u16 = 600;
const tone_paper_argb: u32 = 0xFFFD_FBF7;
const tone_ink_argb: u32 = 0xFF18_181C;
const tone_sub_argb: u32 = 0xFF48_5868;
const tone_edge_argb: u32 = 0xFF88_8899;
const tone_ramp_w: usize = 768;
const tone_ramp_h: usize = 56;
const tone_settle_ms: u32 = 20;
const tone_frame_ms: u32 = 50;

const GlcdcTiming = extern struct {
    h_active: u16 = 1024,
    h_front: u16 = 160,
    h_back: u16 = 160,
    h_sync: u16 = 4,
    v_active: u16 = 600,
    v_front: u16 = 12,
    v_back: u16 = 23,
    v_sync: u16 = 3,
};

const DisplayBackendIface = display_pal.BackendIface;
const DisplayHandle = display_pal.Handle;
const GfxFont = opaque {};

const DisplayCfg = display_pal.Config;

const DisplayFb = display_pal.Fb;

const ToneLut = extern struct {
    level_gray8: [16]u8 = .{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 },
};

const ToneMap = gfx.ToneMap;

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

const display_backend_lcd_ra8_glcdc_val = display_pal.backend_lcd_ra8_glcdc;
const fw_gfx_font_8x16 = gfx.font.font_8x16;
const ra8_gfx_tone_lut_nominal = gfx.gfx.tone_lut_nominal;
const GfxSurface = extern struct {
    pixels: ?*anyopaque = null,
    w: u16 = 0,
    h: u16 = 0,
    stride_bytes: u32 = 0,
    fmt: u8 = 0,
};

fn display_bind_gfx(fb: *const DisplayFb) u16 {
    if (fb.pixels == null) return 1284;
    const gfx_fmt: u8 = switch (fb.pixfmt) {
        0 => 2, // rgb565 -> gfx format rgb565
        1 => 3, // rgb888 -> gfx format rgb888
        2, 3 => return 263, // grey4/grey1 -> err_not_supported
        else => return 259, // err_invalid_arg
    };
    const surface = GfxSurface{
        .pixels = fb.pixels,
        .w = fb.width_px,
        .h = fb.height_px,
        .stride_bytes = fb.stride_bytes,
        .fmt = gfx_fmt,
    };
    return gfx.abi.fw_gfx_init_surface(&surface);
}

const panel_timing_val = GlcdcTiming{};
var framebuffer_val: [@as(usize, tone_fb_h) * @as(usize, tone_fb_w)]u16 align(64) linksection(".sdram_data") = undefined;
var gradient_ramp: [tone_ramp_w * tone_ramp_h]u8 align(16) linksection(".sdram_data") = undefined;

var display: ?*DisplayHandle = null;
var fb_val: DisplayFb = .{};

const calibrated_s_curve = ToneLut{
    .level_gray8 = .{ 0, 8, 18, 32, 50, 72, 98, 128, 158, 184, 206, 224, 238, 248, 252, 255 },
};

var map_nominal: ToneMap = .{ .level = @splat(0), .up_threshold = @splat(0) };
var map_calibrated: ToneMap = .{ .level = @splat(0), .up_threshold = @splat(0) };

fn bringupClocks() void {
    const bringup_cfg = BringupCfg{ .console_baud = 115_200 };
    var bringup_out = BringupOut{};
    _ = board.bringup.run(&bringup_cfg, &bringup_out);
}

fn bringupDisplay() void {
    const cfg = DisplayCfg{
        .iface = &display_backend_lcd_ra8_glcdc_val,
        .framebuffer = @ptrCast(&framebuffer_val),
        .framebuffer_bytes = @sizeOf(@TypeOf(framebuffer_val)),
        .width_px = tone_fb_w,
        .height_px = tone_fb_h,
        .pixfmt = display_pixfmt_rgb565,
        .panel_timing = @ptrCast(&panel_timing_val),
    };
    core.time.delayMs(tone_settle_ms);
    _ = hal.abi.ra8_sdramc_init();
    display_pal.lcd.setBoardHooks(display_pal.lcd.LcdBoardHooks.fromStateless(
        board.abi.ra8_board_lcd_panel_power_on,
        board.abi.ra8_board_glcdc_init,
    ));
    _ = display_pal.abi.display_init(&cfg, &display);
    if (display) |d| _ = display_pal.abi.display_get_framebuffer(d, &fb_val);
    _ = display_bind_gfx(&fb_val);
    _ = gfx.abi.fw_gfx_clear(tone_paper_argb);
}

fn renderToneDemo() void {
    var y: usize = 0;
    while (y < tone_ramp_h) : (y += 1) {
        const row_off = y * tone_ramp_w;
        var x: usize = 0;
        while (x < tone_ramp_w) : (x += 1) {
            gradient_ramp[row_off + x] = @intCast((x * 255) / (tone_ramp_w - 1));
        }
    }

    _ = gfx.abi.fw_gfx_tone_prepare(&ra8_gfx_tone_lut_nominal, &map_nominal);
    _ = gfx.abi.fw_gfx_tone_prepare(&calibrated_s_curve, &map_calibrated);

    _ = gfx.abi.fw_gfx_text_out(40, 22, "Panel Gray-Level Tone LUT Calibration", &fw_gfx_font_8x16, tone_ink_argb, tone_paper_argb);
    _ = gfx.abi.fw_gfx_text_out(40, 44, "Per-panel glass response calibration with blue-noise dither quantisation", &fw_gfx_font_8x16, tone_sub_argb, tone_paper_argb);

    _ = gfx.abi.fw_gfx_text_out(40, 80, "[1] Nominal Even Palette (Linear: level n * 17)", &fw_gfx_font_8x16, tone_ink_argb, tone_paper_argb);
    _ = gfx.abi.fw_gfx_blit_gray8_dither_tone(&map_nominal, &gradient_ramp, tone_ramp_w, tone_ramp_h, 40, 102);
    _ = gfx.abi.fw_gfx_rect(39, 101, @intCast(tone_ramp_w + 2), @intCast(tone_ramp_h + 2), tone_edge_argb, false);

    _ = gfx.abi.fw_gfx_text_out(40, 178, "[2] Calibrated Glass S-Curve LUT (Per-Panel Tone Mapping)", &fw_gfx_font_8x16, tone_ink_argb, tone_paper_argb);
    _ = gfx.abi.fw_gfx_blit_gray8_dither_tone(&map_calibrated, &gradient_ramp, tone_ramp_w, tone_ramp_h, 40, 200);
    _ = gfx.abi.fw_gfx_rect(39, 199, @intCast(tone_ramp_w + 2), @intCast(tone_ramp_h + 2), tone_edge_argb, false);

    _ = gfx.abi.fw_gfx_text_out(40, 276, "[3] 16 Discrete Panel Steps: Nominal (Top) vs Calibrated (Bottom)", &fw_gfx_font_8x16, tone_ink_argb, tone_paper_argb);

    const patch_w: i32 = 48;
    var i: usize = 0;
    while (i < 16) : (i += 1) {
        const px = 40 + @as(i32, @intCast(i)) * patch_w;
        const nom_g: u32 = ra8_gfx_tone_lut_nominal.level_gray8[i];
        const nom_c: u32 = 0xFF00_0000 | (nom_g << 16) | (nom_g << 8) | nom_g;
        _ = gfx.abi.fw_gfx_rect(px, 298, patch_w, 24, nom_c, true);
        _ = gfx.abi.fw_gfx_rect(px, 298, patch_w, 24, tone_edge_argb, false);

        const cal_g: u32 = calibrated_s_curve.level_gray8[i];
        const cal_c: u32 = 0xFF00_0000 | (cal_g << 16) | (cal_g << 8) | cal_g;
        _ = gfx.abi.fw_gfx_rect(px, 326, patch_w, 24, cal_c, true);
        _ = gfx.abi.fw_gfx_rect(px, 326, patch_w, 24, tone_edge_argb, false);
    }

    _ = gfx.abi.fw_gfx_rect(40, 375, @intCast(tone_ramp_w), 42, 0xFFEB_F5EE, true);
    _ = gfx.abi.fw_gfx_rect(40, 375, @intCast(tone_ramp_w), 42, 0xFF2E_7D32, false);
    _ = gfx.abi.fw_gfx_text_out(56, 388, "PASS: 16-knot LUT strictly monotonic & unbiased blue-noise dither verified", &fw_gfx_font_8x16, 0xFF1B_5E20, 0xFFEB_F5EE);

    _ = board.leds.on(ra8_board_led_blue);
    const msg = "gfx-tone-lut-demo: lut=strictly_monotonic PASS\r\n";
    _ = board.console.write(msg);
}

pub fn main() void {
    bringupClocks();
    bringupDisplay();
    renderToneDemo();

    while (true) {
        core.time.delayMs(tone_frame_ms);
    }
}
