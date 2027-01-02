//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Canonical display PAL example: animated scrolling colour bars.

const core = @import("fw_core");
const board = @import("ra8_board");
const display_pal = @import("ra8_display_pal");

const ok: u16 = 0;

const app_fb_w: u16 = 512;
const app_fb_h: u16 = 512;
const app_bar_count: usize = 6;
const ra8_board_fb_align_bytes: usize = 64;

const app_color_red: u16 = 0xF800;
const app_color_yellow: u16 = 0xFFE0;
const app_color_green: u16 = 0x07E0;
const app_color_cyan: u16 = 0x07FF;
const app_color_blue: u16 = 0x001F;
const app_color_magenta: u16 = 0xF81F;

const app_frame_period_ms: u32 = 60;
const app_powerup_ms: u32 = 500;

const ra8_board_bringup_led1: u32 = 1;
const ra8_board_bringup_led3: u32 = 4;
const ra8_board_led_blue: u8 = 0;
const ra8_board_led_red: u8 = 2;

const display_pixfmt_rgb565: u8 = 0;
const display_refresh_fast_val: u8 = 0;
const display_refresh_quality_val: u8 = 1;
const display_refresh_init: u8 = 2;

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

const panel_ek_ra8d2_timing = Ra8GlcdcTiming{
    .h_active = 1024,
    .h_front = 160,
    .h_back = 160,
    .h_sync = 4,
    .v_active = 600,
    .v_front = 12,
    .v_back = 23,
    .v_sync = 3,
};

const display_backend_lcd_ra8_glcdc_val = display_pal.backend_lcd_ra8_glcdc;

var framebuffer_val: [@as(usize, app_fb_w) * @as(usize, app_fb_h)]u16 align(ra8_board_fb_align_bytes) = @splat(0);

const app_display_cfg = display_pal.Config{
    .iface = &display_backend_lcd_ra8_glcdc_val,
    .framebuffer = &framebuffer_val,
    .framebuffer_bytes = @sizeOf(@TypeOf(framebuffer_val)),
    .width_px = app_fb_w,
    .height_px = app_fb_h,
    .pixfmt = display_pixfmt_rgb565,
    .panel_timing = &panel_ek_ra8d2_timing,
};

var display: ?*display_pal.Handle = null;
var caps: display_pal.Caps = .{};
var fb: display_pal.Fb = .{};
var scroll_offset_val: u32 = 0;

pub export var g_display_pal_frame: u32 = 0;
pub export var g_display_pal_err: u32 = 0;

fn recordErr() void {
    const err_ptr: *volatile u32 = &g_display_pal_err;
    err_ptr.* +%= 1;
}

const palette = [app_bar_count]u16{
    app_color_red,
    app_color_yellow,
    app_color_green,
    app_color_cyan,
    app_color_blue,
    app_color_magenta,
};

fn appPanicHalt() noreturn {
    recordErr();
    _ = board.leds.on(ra8_board_led_red);
    while (true) {
        asm volatile ("wfi");
    }
}

fn appBringupClocks() void {
    const bringup_cfg = board.bringup.Cfg{
        .leds_mask = ra8_board_bringup_led1 | ra8_board_bringup_led3,
        .enable_interrupts = true,
    };
    var bringup_out = board.bringup.Rates{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != ok) appPanicHalt();
}

fn appBringupDisplay() void {
    display_pal.lcd.setBoardHooks(display_pal.lcd.LcdBoardHooks.fromStateless(
        board.abi.ra8_board_lcd_panel_power_on,
        board.abi.ra8_board_glcdc_init,
    ));
    if (display_pal.abi.display_init(&app_display_cfg, &display) != ok) appPanicHalt();
    if (display_pal.abi.display_get_caps(display, &caps) != ok) appPanicHalt();
    if (display_pal.abi.display_get_framebuffer(display, &fb) != ok) appPanicHalt();
}

fn appPaintBars(scroll_offset: u32) void {
    const pixels: [*]u16 = @ptrCast(@alignCast(fb.pixels));
    const bar_height: u16 = @intCast(fb.height_px / app_bar_count);
    for (0..fb.height_px) |y| {
        const row = (@as(u32, @intCast(y)) + scroll_offset) / @as(u32, bar_height);
        const colour = palette[row % app_bar_count];
        const row_off = @as(u32, @intCast(y)) * @as(u32, fb.width_px);
        for (0..fb.width_px) |x| {
            pixels[row_off + @as(u32, @intCast(x))] = colour;
        }
    }
}

pub fn main() void {
    appBringupClocks();
    core.time.delayMs(app_powerup_ms);
    appBringupDisplay();

    const hint: u8 = if (caps.continuous_refresh) display_refresh_fast_val else display_refresh_quality_val;
    if (display_pal.abi.display_clear(display, 0x0000) != ok) appPanicHalt();
    if (display_pal.abi.display_flush(display, display_pal.abi.display_full_rect(display), display_refresh_init) != ok) appPanicHalt();

    const frame_ptr: *volatile u32 = &g_display_pal_frame;
    while (true) {
        appPaintBars(scroll_offset_val);
        if (display_pal.abi.display_flush(display, display_pal.abi.display_full_rect(display), hint) != ok) {
            recordErr();
            break;
        }
        if (board.leds.toggle(ra8_board_led_blue) != ok) {
            recordErr();
            break;
        }
        frame_ptr.* +%= 1;
        scroll_offset_val = (scroll_offset_val + 1) % fb.height_px;
        core.time.delayMs(app_frame_period_ms);
    }
    appPanicHalt();
}
