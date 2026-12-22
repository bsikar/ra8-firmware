//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! GLCDC framebuffer bringup drawing a yellow X on a dark blue backdrop.

const k_ra8_ok: u16 = 0;

const k_fb_w: u16 = 512;
const k_fb_h: u16 = 512;
const k_ra8_board_fb_align_bytes: usize = 64;
const k_color_bg: u16 = 0x001F;
const k_color_x: u16 = 0xFFE0;
const k_lcd_x_thickness: i32 = 4;
const k_lcd_powerup_delay_ms: u32 = 500;
const k_lcd_heartbeat_ms: u32 = 500;

const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_board_bringup_led3: u32 = 4;
const k_ra8_board_led_blue: u8 = 0;
const k_ra8_board_led_red: u8 = 2;
const k_display_pixfmt_rgb565: u8 = 0;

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

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

const DisplayFbCfg = extern struct {
    pixels: ?*anyopaque = null,
    bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: u8 = 0,
};

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_led_on(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_on(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_on(led));
}
inline fn ra8_board_led_toggle(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
extern fn display_pal_bind_glcdc(out: *?*anyopaque, fb: *const DisplayFbCfg, timing: *const Ra8GlcdcTiming) callconv(.c) u16;

var s_framebuffer: [@as(usize, k_fb_w) * @as(usize, k_fb_h)]u16 align(k_ra8_board_fb_align_bytes) = @splat(0);

const k_lcd_draw_x_fb_cfg = DisplayFbCfg{
    .pixels = &s_framebuffer,
    .bytes = @sizeOf(@TypeOf(s_framebuffer)),
    .width_px = k_fb_w,
    .height_px = k_fb_h,
    .pixfmt = k_display_pixfmt_rgb565,
};

fn lcdPanicHalt() noreturn {
    _ = ra8_board_led_on(k_ra8_board_led_red);
    while (true) {
        asm volatile ("wfi");
    }
}

fn lcdFbFill(color: u16) void {
    for (&s_framebuffer) |*px| {
        px.* = color;
    }
    asm volatile ("dsb" ::: .{ .memory = true });
}

fn lcdDrawX(color: u16) void {
    for (0..k_fb_w) |x| {
        const xi: i32 = @intCast(x);
        const y_down = @divTrunc(xi * @as(i32, k_fb_h), @as(i32, k_fb_w));
        const y_up = (@as(i32, k_fb_h) - 1) - y_down;
        var dy: i32 = -k_lcd_x_thickness;
        while (dy <= k_lcd_x_thickness) : (dy += 1) {
            const yy_down = y_down + dy;
            const yy_up = y_up + dy;
            if (yy_down >= 0 and yy_down < k_fb_h) {
                s_framebuffer[@as(usize, @intCast(yy_down)) * k_fb_w + x] = color;
            }
            if (yy_up >= 0 and yy_up < k_fb_h) {
                s_framebuffer[@as(usize, @intCast(yy_up)) * k_fb_w + x] = color;
            }
        }
    }
    asm volatile ("dsb" ::: .{ .memory = true });
}

fn lcdBringupClocks() void {
    const bringup_cfg = Ra8BoardBringupCfg{
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led3,
        .enable_interrupts = true,
    };
    var bringup_out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) lcdPanicHalt();
}

fn lcdBringupPanel() void {
    var d: ?*anyopaque = null;
    if (display_pal_bind_glcdc(&d, &k_lcd_draw_x_fb_cfg, &k_panel_ek_ra8d2_timing) != k_ra8_ok) {
        lcdPanicHalt();
    }
}

pub fn main() void {
    lcdBringupClocks();
    ra8_delay_ms(k_lcd_powerup_delay_ms);
    lcdFbFill(k_color_bg);
    lcdDrawX(k_color_x);
    lcdBringupPanel();
    while (true) {
        _ = ra8_board_led_toggle(k_ra8_board_led_blue);
        ra8_delay_ms(k_lcd_heartbeat_ms);
    }
}
