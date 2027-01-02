//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Combined GLCDC + DRW (Dave2D) hardware-accelerated RGB565 compositor
//! with live pixel region & FNV-1a CRC verification for EK-RA8D2.

const core = @import("fw_core");
const board = @import("ra8_board");
const hal = @import("ra8_hal");
const display_pal = @import("ra8_display_pal");

const ok: u16 = 0;
const uart_baud: u32 = 115_200;
const fb_w: u16 = 128;
const fb_h: u16 = 128;
const fb_pixels: usize = @as(usize, fb_w) * @as(usize, fb_h);
const display_pixfmt_rgb565: u8 = 0;
const drw_writefmt_rgb565: u8 = 1;
const drw_idle_budget: u32 = 200_000;

const color_bg_argb: u32 = 0xFF102050;
const color_green_argb: u32 = 0xFF20C040;
const color_red_a80_argb: u32 = 0x80E03030;

const fnv_offset: u32 = 2166136261;
const fnv_prime: u32 = 16777619;
const hex_digits = "0123456789ABCDEF";

const GlcdcTiming = extern struct {
    h_active: u16 = 1024,
    h_front: u16 = 160,
    h_back: u16 = 160,
    h_sync: u16 = 20,
    v_active: u16 = 600,
    v_front: u16 = 12,
    v_back: u16 = 23,
    v_sync: u16 = 3,
};

const Ra8DrwConfig = extern struct {
    framebuffer_addr: usize,
    pitch_px: u16,
    format: u8,
    enable_caches: bool,
    enable_buffered_writes: bool,
};

const Ra8DrwRect = extern struct {
    x: i16,
    y: i16,
    width_px: u16,
    height_px: u16,
    color_argb8888: u32,
};

const Ra8DrwBlend = extern struct {
    use_alpha_channel: bool,
    src_factor: bool,
    dst_factor: bool,
    src_invert: bool,
    dst_invert: bool,
    src_factor_alpha: bool,
    dst_factor_alpha: bool,
    src_invert_alpha: bool,
    dst_invert_alpha: bool,
    use_color2_dst: bool,
    global_alpha: u8,
};

const panel_timing = GlcdcTiming{};
var framebuffer: [fb_pixels]u16 align(64) = @splat(0);

export var g_comp_crc: u32 = 0;
export var g_comp_drw_rev: u32 = 0;
export var g_comp_glcdc_sts: u32 = 0;
export var g_comp_ok: u32 = 0;

fn panicHalt() noreturn {
    while (true) asm volatile ("wfi");
}

fn writeStr(s: []const u8) void {
    _ = board.console.write(s);
}

fn writeHex32(val: u32) void {
    var buf: [8]u8 = undefined;
    for (0..8) |i| {
        const shift: u5 = @intCast((7 - i) * 4);
        buf[i] = hex_digits[@intCast((val >> shift) & 0xF)];
    }
    writeStr(&buf);
}

fn pxAt(x: usize, y: usize) u16 {
    return framebuffer[y * @as(usize, fb_w) + x];
}

fn framebufferHash() u32 {
    const bytes = @as([*]const u8, @ptrCast(&framebuffer))[0 .. fb_pixels * 2];
    var h: u32 = fnv_offset;
    for (bytes) |b| {
        h = (h ^ b) *% fnv_prime;
    }
    return h;
}

fn fillRect(x: i16, y: i16, w: u16, h: u16, argb: u32) u16 {
    const rect = Ra8DrwRect{
        .x = x,
        .y = y,
        .width_px = w,
        .height_px = h,
        .color_argb8888 = argb,
    };
    const err = hal.abi.ra8_drw_fill_rect(&rect);
    if (err != ok) return err;
    return hal.abi.ra8_drw_wait_idle(drw_idle_budget);
}

fn runCompositor() bool {
    // 1. Bring up GLCDC layer 1 bound to `framebuffer`.
    const disp_cfg = display_pal.Config{
        .iface = &display_pal.backend_lcd_ra8_glcdc,
        .framebuffer = @ptrCast(&framebuffer),
        .framebuffer_bytes = fb_pixels * 2,
        .width_px = fb_w,
        .height_px = fb_h,
        .pixfmt = display_pixfmt_rgb565,
        .panel_timing = @ptrCast(&panel_timing),
    };
    var disp_opt: ?*display_pal.Handle = null;
    display_pal.lcd.setBoardHooks(display_pal.lcd.LcdBoardHooks.fromStateless(
        board.abi.ra8_board_lcd_panel_power_on,
        board.abi.ra8_board_glcdc_init,
    ));
    if (display_pal.abi.display_init(&disp_cfg, &disp_opt) != ok) return false;
    const disp = disp_opt orelse return false;

    var fb_info = display_pal.Fb{};
    if (display_pal.abi.display_get_framebuffer(disp, &fb_info) != ok) return false;
    if (fb_info.pixels != @as(?*anyopaque, @ptrCast(&framebuffer))) return false;

    var glcdc_sts: u32 = 0;
    if (hal.direct.ra8_glcdc_get_status(&glcdc_sts) != ok) return false;
    @as(*volatile u32, &g_comp_glcdc_sts).* = glcdc_sts;

    // 2. Bind DRW (Dave2D) to the exact same live GLCDC RGB565 framebuffer.
    var rev: u32 = 0;
    if (hal.abi.ra8_drw_get_hwrevision(&rev) == ok) {
        @as(*volatile u32, &g_comp_drw_rev).* = rev;
    }
    const drw_cfg = Ra8DrwConfig{
        .framebuffer_addr = @intFromPtr(&framebuffer[0]),
        .pitch_px = fb_w,
        .format = drw_writefmt_rgb565,
        .enable_caches = false,
        .enable_buffered_writes = false,
    };
    if (hal.abi.ra8_drw_init(&drw_cfg) != ok) return false;

    // 3. Composite opaque background + opaque green layer + alpha-blended red overlay.
    const opaque_blend = Ra8DrwBlend{
        .use_alpha_channel = false,
        .src_factor = false,
        .dst_factor = false,
        .src_invert = false,
        .dst_invert = false,
        .src_factor_alpha = false,
        .dst_factor_alpha = false,
        .src_invert_alpha = false,
        .dst_invert_alpha = false,
        .use_color2_dst = false,
        .global_alpha = 0xFF,
    };
    if (hal.abi.ra8_drw_set_blend(&opaque_blend) != ok) return false;
    if (fillRect(0, 0, fb_w, fb_h, color_bg_argb) != ok) return false;
    if (fillRect(16, 16, 64, 64, color_green_argb) != ok) return false;

    const alpha_blend = Ra8DrwBlend{
        .use_alpha_channel = true,
        .src_factor = true,
        .dst_factor = true,
        .src_invert = false,
        .dst_invert = true,
        .src_factor_alpha = false,
        .dst_factor_alpha = false,
        .src_invert_alpha = false,
        .dst_invert_alpha = false,
        .use_color2_dst = false,
        .global_alpha = 0x80,
    };
    if (hal.abi.ra8_drw_set_blend(&alpha_blend) != ok) return false;
    if (fillRect(48, 48, 64, 64, color_red_a80_argb) != ok) return false;

    _ = hal.abi.ra8_cache_dcache_clean_invalidate_by_addr(&framebuffer, @sizeOf(@TypeOf(framebuffer)));
    asm volatile ("dsb" ::: .{ .memory = true });

    const full_rect = display_pal.abi.display_full_rect(disp);
    if (display_pal.abi.display_flush(disp, full_rect, 0) != ok) return false;

    // 4. Verify all four composited regions are distinct and non-zero.
    const bg_px = pxAt(4, 4);
    const green_px = pxAt(24, 24);
    const overlap_px = pxAt(56, 56);
    const red_px = pxAt(96, 96);
    if (bg_px == 0 or green_px == 0 or overlap_px == 0 or red_px == 0) return false;
    if (bg_px == green_px or bg_px == red_px or green_px == overlap_px or red_px == overlap_px) return false;

    return true;
}

pub fn main() void {
    const cfg = board.bringup.Cfg{
        .console_baud = uart_baud,
        .leds_mask = board.bringup.Leds.led1 | board.bringup.Leds.led2,
    };
    var rates = board.bringup.Rates{};
    if (board.bringup.run(&cfg, &rates) != ok) panicHalt();
    hal.isr.enableGlobals();

    writeStr("glcdc_drw_compositor: boot\r\n");

    if (!runCompositor()) {
        _ = board.leds.on(board.leds.led2);
        writeStr("glcdc_drw_compositor: FAIL\r\n");
        _ = board.console.flush();
        panicHalt();
    }

    const crc = framebufferHash();
    @as(*volatile u32, &g_comp_crc).* = crc;
    @as(*volatile u32, &g_comp_ok).* = 1;
    _ = board.leds.on(board.leds.led1);

    writeStr("glcdc_drw_compositor: PASS dim=128x128 crc=0x");
    writeHex32(crc);
    writeStr(" rev=0x");
    writeHex32(@as(*const volatile u32, &g_comp_drw_rev).*);
    writeStr("\r\n");
    _ = board.console.flush();

    while (true) {
        core.time.delayMs(1000);
        _ = board.leds.toggle(board.leds.led1);
    }
}
