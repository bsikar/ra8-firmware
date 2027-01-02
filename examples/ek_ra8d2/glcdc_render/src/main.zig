//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Headless on-silicon HIL gate for the GLCDC layer-1 render path.

const board = @import("ra8_board");
const hal = @import("ra8_hal");
const display_pal = @import("ra8_display_pal");

const ok: u16 = 0;
const display_pixfmt_rgb565: u8 = 0;
const gh_fb_w: u16 = 512;
const gh_fb_h: u16 = 512;
const gh_x_thickness: i32 = 4;
const gh_color_bg: u16 = 0x001F;
const gh_color_x: u16 = 0xFFE0;
const gh_color_border: u16 = 0xFFFF;
const gh_uart_baud: u32 = 115_200;
const gh_fnv_offset: u32 = 2166136261;
const gh_fnv_prime: u32 = 16777619;
const gh_fb_pixels: usize = @as(usize, gh_fb_w) * @as(usize, gh_fb_h);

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

const DisplayCfg = display_pal.Config;

const DisplayFb = display_pal.Fb;

const BringupCfg = board.bringup.Cfg;

const BringupOut = board.bringup.Rates;

const display_backend_lcd_ra8_glcdc_val = display_pal.backend_lcd_ra8_glcdc;
const ra8_glcdc_get_status = hal.direct.ra8_glcdc_get_status;
const panel_timing_val = GlcdcTiming{};
var framebuffer_val: [gh_fb_pixels]u16 align(64) = undefined;

export var g_glcdc_hil_crc: u32 = 0;
export var g_glcdc_hil_status: u32 = 0;
export var g_glcdc_hil_ok: u32 = 0;
export var g_glcdc_hil_heartbeat: u32 = 0;

const msg_boot = "glcdc-hil: boot\r\n";
const msg_fail_glcdc = "glcdc-hil: FAIL glcdc\r\n";
const msg_pre = "glcdc-hil: layer1=ok dim=";
const msg_x = "x";
const msg_crc = " crc=";
const msg_pass = " PASS\r\n";
const hex_digits = "0123456789ABCDEF";

fn printStr(s: []const u8) void {
    _ = board.console.write(s);
}

fn panicHalt() noreturn {
    asm volatile ("bkpt #0");
    while (true) asm volatile ("wfi");
}

fn printHex(value: u32) void {
    var i: u32 = 0;
    while (i < 8) : (i += 1) {
        const shift: u5 = @intCast((7 - i) * 4);
        const nib: usize = @intCast((value >> shift) & 0xF);
        printStr(hex_digits[nib .. nib + 1]);
    }
}

fn printUint(value_in: u32) void {
    var value = value_in;
    var buf: [10]u8 = undefined;
    var n: usize = 0;
    if (value == 0) {
        buf[0] = '0';
        n = 1;
    }
    while (value > 0 and n < buf.len) {
        buf[n] = @intCast('0' + (value % 10));
        n += 1;
        value /= 10;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        printStr(buf[n - 1 - i ..][0..1]);
    }
}

fn renderPattern() void {
    @memset(&framebuffer_val, gh_color_bg);
    const w: usize = gh_fb_w;
    const h: i32 = gh_fb_h;
    var x: i32 = 0;
    while (x < gh_fb_w) : (x += 1) {
        var dy: i32 = -gh_x_thickness;
        while (dy <= gh_x_thickness) : (dy += 1) {
            const yy_dn = x + dy;
            const yy_up = (h - 1 - x) + dy;
            if (yy_dn >= 0 and yy_dn < h) {
                framebuffer_val[@as(usize, @intCast(yy_dn)) * w + @as(usize, @intCast(x))] = gh_color_x;
            }
            if (yy_up >= 0 and yy_up < h) {
                framebuffer_val[@as(usize, @intCast(yy_up)) * w + @as(usize, @intCast(x))] = gh_color_x;
            }
        }
    }
    const last_row = (@as(usize, gh_fb_h) - 1) * w;
    var cx: usize = 0;
    while (cx < w) : (cx += 1) {
        framebuffer_val[cx] = gh_color_border;
        framebuffer_val[last_row + cx] = gh_color_border;
    }
    var cy: usize = 0;
    while (cy < gh_fb_h) : (cy += 1) {
        const row = cy * w;
        framebuffer_val[row] = gh_color_border;
        framebuffer_val[row + w - 1] = gh_color_border;
    }
    asm volatile ("dsb" ::: .{ .memory = true });
}

fn framebufferHash() u32 {
    const bytes = @as([*]const u8, @ptrCast(&framebuffer_val))[0 .. gh_fb_pixels * 2];
    var hsh: u32 = gh_fnv_offset;
    for (bytes) |b| {
        hsh = (hsh ^ b) *% gh_fnv_prime;
    }
    return hsh;
}

fn glcdcProgrammed() bool {
    const cfg = DisplayCfg{
        .iface = &display_backend_lcd_ra8_glcdc_val,
        .framebuffer = @ptrCast(&framebuffer_val),
        .framebuffer_bytes = gh_fb_pixels * 2,
        .width_px = gh_fb_w,
        .height_px = gh_fb_h,
        .pixfmt = display_pixfmt_rgb565,
        .panel_timing = @ptrCast(&panel_timing_val),
    };
    var d: ?*DisplayHandle = null;
    display_pal.lcd.setBoardHooks(display_pal.lcd.LcdBoardHooks.fromStateless(
        board.abi.ra8_board_lcd_panel_power_on,
        board.abi.ra8_board_glcdc_init,
    ));
    if (display_pal.abi.display_init(&cfg, &d) != ok) return false;
    const disp = d orelse return false;
    var fb = DisplayFb{};
    if (display_pal.abi.display_get_framebuffer(disp, &fb) != ok) return false;
    if (fb.pixels != @as(?*anyopaque, @ptrCast(&framebuffer_val))) return false;
    var status_mask: u32 = 0;
    if (ra8_glcdc_get_status(&status_mask) != ok) return false;
    @as(*volatile u32, &g_glcdc_hil_status).* = status_mask;
    return true;
}

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{ .console_baud = gh_uart_baud };
    var bringup_out = BringupOut{};
    if (board.bringup.run(&bringup_cfg, &bringup_out) != ok) panicHalt();
}

pub fn main() void {
    setupOrHalt();
    hal.isr.enableGlobals();
    printStr(msg_boot);

    renderPattern();
    if (!glcdcProgrammed()) {
        printStr(msg_fail_glcdc);
        while (true) asm volatile ("wfi");
    }
    @as(*volatile u32, &g_glcdc_hil_ok).* = 1;
    const crc = framebufferHash();
    @as(*volatile u32, &g_glcdc_hil_crc).* = crc;

    printStr(msg_pre);
    printUint(gh_fb_w);
    printStr(msg_x);
    printUint(gh_fb_h);
    printStr(msg_crc);
    printHex(crc);
    printStr(msg_pass);

    while (true) {
        const hb: *volatile u32 = &g_glcdc_hil_heartbeat;
        hb.* += 1;
        asm volatile ("wfi");
    }
}
