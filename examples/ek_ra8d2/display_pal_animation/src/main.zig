//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Canonical display PAL example: animated scrolling colour bars.

const core = @import("fw_core");
const board = @import("ra8_board");
const display_pal = @import("ra8_display_pal");

const k_ra8_ok: u16 = 0;

const k_app_fb_w: u16 = 512;
const k_app_fb_h: u16 = 512;
const k_app_bar_count: usize = 6;
const k_ra8_board_fb_align_bytes: usize = 64;

const k_app_color_red: u16 = 0xF800;
const k_app_color_yellow: u16 = 0xFFE0;
const k_app_color_green: u16 = 0x07E0;
const k_app_color_cyan: u16 = 0x07FF;
const k_app_color_blue: u16 = 0x001F;
const k_app_color_magenta: u16 = 0xF81F;

const k_app_frame_period_ms: u32 = 60;
const k_app_powerup_ms: u32 = 500;

const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_board_bringup_led3: u32 = 4;
const k_ra8_board_led_blue: u8 = 0;
const k_ra8_board_led_red: u8 = 2;

const k_display_pixfmt_rgb565: u8 = 0;
const k_display_refresh_fast: u8 = 0;
const k_display_refresh_quality: u8 = 1;
const k_display_refresh_init: u8 = 2;

const Ra8GlcdcTiming = extern struct {
    h_active: u16 = 0,
    h_front: u16 = 0,
    h_back: u16 = 0,
    h_sync: u16 = 0,
    v_active: u16 = 0,
    v_front: u16 = 0,
    v_back: u16 = 0,
    v_sync: u16 = 0,
};

const k_panel_ek_ra8d2_timing = Ra8GlcdcTiming{
    .h_active = 1024,
    .h_front = 160,
    .h_back = 160,
    .h_sync = 4,
    .v_active = 600,
    .v_front = 12,
    .v_back = 23,
    .v_sync = 3,
};

const k_display_backend_lcd_ra8_glcdc = display_pal.backend_lcd_ra8_glcdc;

var s_framebuffer: [@as(usize, k_app_fb_w) * @as(usize, k_app_fb_h)]u16 align(k_ra8_board_fb_align_bytes) = @splat(0);

const k_app_display_cfg = display_pal.Config{
    .iface = &k_display_backend_lcd_ra8_glcdc,
    .framebuffer = &s_framebuffer,
    .framebuffer_bytes = @sizeOf(@TypeOf(s_framebuffer)),
    .width_px = k_app_fb_w,
    .height_px = k_app_fb_h,
    .pixfmt = k_display_pixfmt_rgb565,
    .panel_timing = &k_panel_ek_ra8d2_timing,
};

var s_display: ?*display_pal.Handle = null;
var s_caps: display_pal.Caps = .{};
var s_fb: display_pal.Fb = .{};
var s_scroll_offset: u32 = 0;

const s_palette = [k_app_bar_count]u16{
    k_app_color_red,
    k_app_color_yellow,
    k_app_color_green,
    k_app_color_cyan,
    k_app_color_blue,
    k_app_color_magenta,
};

fn appPanicHalt() noreturn {
    _ = board.leds.on(k_ra8_board_led_red);
    while (true) {
        asm volatile ("wfi");
    }
}

fn appBringupClocks() void {
    const bringup_cfg = board.bringup.Cfg{
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led3,
        .enable_interrupts = true,
    };
    var bringup_out = board.bringup.Rates{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != k_ra8_ok) appPanicHalt();
}

fn appBringupDisplay() void {
    if (display_pal.abi.display_init(&k_app_display_cfg, &s_display) != k_ra8_ok) appPanicHalt();
    if (display_pal.abi.display_get_caps(s_display, &s_caps) != k_ra8_ok) appPanicHalt();
    if (display_pal.abi.display_get_framebuffer(s_display, &s_fb) != k_ra8_ok) appPanicHalt();
}

fn appPaintBars(scroll_offset: u32) void {
    const pixels: [*]u16 = @ptrCast(@alignCast(s_fb.pixels));
    const bar_height: u16 = @intCast(s_fb.height_px / k_app_bar_count);
    for (0..s_fb.height_px) |y| {
        const row = (@as(u32, @intCast(y)) + scroll_offset) / @as(u32, bar_height);
        const colour = s_palette[row % k_app_bar_count];
        const row_off = @as(u32, @intCast(y)) * @as(u32, s_fb.width_px);
        for (0..s_fb.width_px) |x| {
            pixels[row_off + @as(u32, @intCast(x))] = colour;
        }
    }
}

pub fn main() void {
    appBringupClocks();
    core.time.delayMs(k_app_powerup_ms);
    appBringupDisplay();

    const hint: u8 = if (s_caps.continuous_refresh) k_display_refresh_fast else k_display_refresh_quality;
    _ = display_pal.abi.display_clear(s_display, 0x0000);
    _ = display_pal.abi.display_flush(s_display, display_pal.abi.display_full_rect(s_display), k_display_refresh_init);

    while (true) {
        appPaintBars(s_scroll_offset);
        _ = display_pal.abi.display_flush(s_display, display_pal.abi.display_full_rect(s_display), hint);
        _ = board.leds.toggle(k_ra8_board_led_blue);
        s_scroll_offset = (s_scroll_offset + 1) % s_fb.height_px;
        core.time.delayMs(k_app_frame_period_ms);
    }
}
