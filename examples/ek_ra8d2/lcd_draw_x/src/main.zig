//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GLCDC framebuffer bringup drawing a yellow X on a dark blue backdrop.

const core = @import("fw_core");
const board = @import("ra8_board");
const display_pal = @import("ra8_display_pal");

const ok: u16 = 0;

const fb_w: u16 = 512;
const fb_h: u16 = 512;
const ra8_board_fb_align_bytes: usize = 64;
const color_bg: u16 = 0x001F;
const color_x: u16 = 0xFFE0;
const lcd_x_thickness: i32 = 4;
const lcd_powerup_delay_ms: u32 = 500;
const lcd_heartbeat_ms: u32 = 500;

const ra8_board_bringup_led1: u32 = 1;
const ra8_board_bringup_led3: u32 = 4;
const ra8_board_led_blue: u8 = 0;
const ra8_board_led_red: u8 = 2;
const display_pixfmt_rgb565: u8 = 0;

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

const DisplayFbCfg = extern struct {
    pixels: ?*anyopaque = null,
    bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: u8 = 0,
};

var framebuffer: [@as(usize, fb_w) * @as(usize, fb_h)]u16 align(ra8_board_fb_align_bytes) = @splat(0);

const lcd_draw_x_fb_cfg = DisplayFbCfg{
    .pixels = &framebuffer,
    .bytes = @sizeOf(@TypeOf(framebuffer)),
    .width_px = fb_w,
    .height_px = fb_h,
    .pixfmt = display_pixfmt_rgb565,
};

fn lcdPanicHalt() noreturn {
    _ = board.leds.on(ra8_board_led_red);
    while (true) {
        asm volatile ("wfi");
    }
}

fn lcdFbFill(color: u16) void {
    for (&framebuffer) |*px| {
        px.* = color;
    }
    asm volatile ("dsb" ::: .{ .memory = true });
}

fn lcdDrawX(color: u16) void {
    for (0..fb_w) |x| {
        const xi: i32 = @intCast(x);
        const y_down = @divTrunc(xi * @as(i32, fb_h), @as(i32, fb_w));
        const y_up = (@as(i32, fb_h) - 1) - y_down;
        var dy: i32 = -lcd_x_thickness;
        while (dy <= lcd_x_thickness) : (dy += 1) {
            const yy_down = y_down + dy;
            const yy_up = y_up + dy;
            if (yy_down >= 0 and yy_down < fb_h) {
                framebuffer[@as(usize, @intCast(yy_down)) * fb_w + x] = color;
            }
            if (yy_up >= 0 and yy_up < fb_h) {
                framebuffer[@as(usize, @intCast(yy_up)) * fb_w + x] = color;
            }
        }
    }
    asm volatile ("dsb" ::: .{ .memory = true });
}

fn lcdBringupClocks() void {
    const bringup_cfg = board.bringup.Cfg{
        .leds_mask = ra8_board_bringup_led1 | ra8_board_bringup_led3,
        .enable_interrupts = true,
    };
    var bringup_out = board.bringup.Rates{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != ok) lcdPanicHalt();
}

fn lcdBringupPanel() void {
    var d: ?*display_pal.Handle = null;
    display_pal.lcd.setBoardHooks(display_pal.lcd.LcdBoardHooks.fromStateless(
        board.abi.ra8_board_lcd_panel_power_on,
        board.abi.ra8_board_glcdc_init,
    ));
    if (display_pal.abi.display_pal_bind_glcdc(&d, @ptrCast(&lcd_draw_x_fb_cfg), @ptrCast(&panel_ek_ra8d2_timing)) != ok) {
        lcdPanicHalt();
    }
}

pub fn main() void {
    lcdBringupClocks();
    core.time.delayMs(lcd_powerup_delay_ms);
    lcdFbFill(color_bg);
    lcdDrawX(color_x);
    lcdBringupPanel();
    while (true) {
        _ = board.leds.toggle(ra8_board_led_blue);
        core.time.delayMs(lcd_heartbeat_ms);
    }
}
