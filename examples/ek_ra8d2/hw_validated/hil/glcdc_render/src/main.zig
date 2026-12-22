//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Headless on-silicon HIL gate for the GLCDC layer-1 render path.

const k_ra8_ok: u16 = 0;
const k_display_pixfmt_rgb565: u8 = 0;
const k_gh_fb_w: u16 = 512;
const k_gh_fb_h: u16 = 512;
const k_gh_x_thickness: i32 = 4;
const k_gh_color_bg: u16 = 0x001F;
const k_gh_color_x: u16 = 0xFFE0;
const k_gh_color_border: u16 = 0xFFFF;
const k_gh_uart_baud: u32 = 115_200;
const k_gh_fnv_offset: u32 = 2166136261;
const k_gh_fnv_prime: u32 = 16777619;
const k_gh_fb_pixels: usize = @as(usize, k_gh_fb_w) * @as(usize, k_gh_fb_h);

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

const DisplayBackendIface = opaque {};
const DisplayHandle = opaque {};

const DisplayCfg = extern struct {
    iface: *const DisplayBackendIface,
    framebuffer: ?*anyopaque = null,
    framebuffer_bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: u8 = 0,
    panel_timing: ?*const anyopaque = null,
};

const DisplayFb = extern struct {
    pixels: ?*anyopaque = null,
    width_px: u16 = 0,
    height_px: u16 = 0,
    stride_bytes: u32 = 0,
    pixfmt: u8 = 0,
};

const BringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};

const BringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};

extern const k_display_backend_lcd_ra8_glcdc: DisplayBackendIface;
inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
extern fn display_init(cfg: *const DisplayCfg, out_handle: *?*DisplayHandle) u16;
extern fn display_get_framebuffer(d: *const DisplayHandle, out: *DisplayFb) u16;
extern fn ra8_glcdc_get_status(out_mask: *u32) u16;
extern fn ra8_isr_globals_enable() void;

const s_panel_timing = GlcdcTiming{};
var s_framebuffer: [k_gh_fb_pixels]u16 align(64) = undefined;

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
    _ = ra8_board_uart_console_write(s.ptr, s.len);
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
    @memset(&s_framebuffer, k_gh_color_bg);
    const w: usize = k_gh_fb_w;
    const h: i32 = k_gh_fb_h;
    var x: i32 = 0;
    while (x < k_gh_fb_w) : (x += 1) {
        var dy: i32 = -k_gh_x_thickness;
        while (dy <= k_gh_x_thickness) : (dy += 1) {
            const yy_dn = x + dy;
            const yy_up = (h - 1 - x) + dy;
            if (yy_dn >= 0 and yy_dn < h) {
                s_framebuffer[@as(usize, @intCast(yy_dn)) * w + @as(usize, @intCast(x))] = k_gh_color_x;
            }
            if (yy_up >= 0 and yy_up < h) {
                s_framebuffer[@as(usize, @intCast(yy_up)) * w + @as(usize, @intCast(x))] = k_gh_color_x;
            }
        }
    }
    const last_row = (@as(usize, k_gh_fb_h) - 1) * w;
    var cx: usize = 0;
    while (cx < w) : (cx += 1) {
        s_framebuffer[cx] = k_gh_color_border;
        s_framebuffer[last_row + cx] = k_gh_color_border;
    }
    var cy: usize = 0;
    while (cy < k_gh_fb_h) : (cy += 1) {
        const row = cy * w;
        s_framebuffer[row] = k_gh_color_border;
        s_framebuffer[row + w - 1] = k_gh_color_border;
    }
    asm volatile ("dsb" ::: .{ .memory = true });
}

fn framebufferHash() u32 {
    const bytes = @as([*]const u8, @ptrCast(&s_framebuffer))[0 .. k_gh_fb_pixels * 2];
    var hsh: u32 = k_gh_fnv_offset;
    for (bytes) |b| {
        hsh = (hsh ^ b) *% k_gh_fnv_prime;
    }
    return hsh;
}

fn glcdcProgrammed() bool {
    const cfg = DisplayCfg{
        .iface = &k_display_backend_lcd_ra8_glcdc,
        .framebuffer = @ptrCast(&s_framebuffer),
        .framebuffer_bytes = k_gh_fb_pixels * 2,
        .width_px = k_gh_fb_w,
        .height_px = k_gh_fb_h,
        .pixfmt = k_display_pixfmt_rgb565,
        .panel_timing = @ptrCast(&s_panel_timing),
    };
    var d: ?*DisplayHandle = null;
    if (display_init(&cfg, &d) != k_ra8_ok) return false;
    if (d == null) return false;
    var fb = DisplayFb{};
    if (display_get_framebuffer(d.?, &fb) != k_ra8_ok) return false;
    if (fb.pixels != @as(?*anyopaque, @ptrCast(&s_framebuffer))) return false;
    var status_mask: u32 = 0;
    if (ra8_glcdc_get_status(&status_mask) != k_ra8_ok) return false;
    @as(*volatile u32, &g_glcdc_hil_status).* = status_mask;
    return true;
}

fn setupOrHalt() void {
    const bringup_cfg = BringupCfg{ .console_baud = k_gh_uart_baud };
    var bringup_out = BringupOut{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != k_ra8_ok) panicHalt();
}

pub fn main() void {
    setupOrHalt();
    ra8_isr_globals_enable();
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
    printUint(k_gh_fb_w);
    printStr(msg_x);
    printUint(k_gh_fb_h);
    printStr(msg_crc);
    printHex(crc);
    printStr(msg_pass);

    while (true) {
        const hb: *volatile u32 = &g_glcdc_hil_heartbeat;
        hb.* += 1;
        asm volatile ("wfi");
    }
}
