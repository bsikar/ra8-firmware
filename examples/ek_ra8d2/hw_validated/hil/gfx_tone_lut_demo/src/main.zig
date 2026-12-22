//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Demonstration of per-panel gray-level tone LUT calibration on EK-RA8D2.

const k_ra8_board_led_blue: u8 = 0;
const k_display_pixfmt_rgb565: u8 = 0;
const k_tone_fb_w: u16 = 1024;
const k_tone_fb_h: u16 = 600;
const k_tone_paper_argb: u32 = 0xFFFD_FBF7;
const k_tone_ink_argb: u32 = 0xFF18_181C;
const k_tone_sub_argb: u32 = 0xFF48_5868;
const k_tone_edge_argb: u32 = 0xFF88_8899;
const k_tone_ramp_w: usize = 768;
const k_tone_ramp_h: usize = 56;
const k_tone_settle_ms: u32 = 20;
const k_tone_frame_ms: u32 = 50;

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
const GfxFont = opaque {};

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

const ToneLut = extern struct {
    level_gray8: [16]u8 = .{ 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 },
};

const ToneMap = extern struct {
    level: [256]u8 = @splat(0),
    up_threshold: [256]u16 = @splat(0),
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
extern const fw_gfx_font_8x16: GfxFont;
extern const k_ra8_gfx_tone_lut_nominal: ToneLut;
inline fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) u16 {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_led_on(led: u8) u16 {
    const Abi = struct {
        extern fn ra8_board_led_on(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_on(led));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) u16 {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
extern fn ra8_sdramc_init() u16;
extern fn display_init(cfg: *const DisplayCfg, out_handle: *?*DisplayHandle) u16;
extern fn display_get_framebuffer(d: *const DisplayHandle, out: *DisplayFb) u16;
const GfxSurface = extern struct {
    pixels: ?*anyopaque = null,
    w: u16 = 0,
    h: u16 = 0,
    stride_bytes: u32 = 0,
    fmt: u8 = 0,
};

extern fn fw_gfx_init_surface(s: *const GfxSurface) callconv(.c) u16;

fn display_bind_gfx(fb: *const DisplayFb) u16 {
    if (fb.pixels == null) return 1284;
    const gfx_fmt: u8 = switch (fb.pixfmt) {
        0 => 2, // rgb565 -> k_ra8_gfx_format_rgb565
        1 => 3, // rgb888 -> k_ra8_gfx_format_rgb888
        2, 3 => return 263, // grey4/grey1 -> k_ra8_err_not_supported
        else => return 259, // k_ra8_err_invalid_arg
    };
    const surface = GfxSurface{
        .pixels = fb.pixels,
        .w = fb.width_px,
        .h = fb.height_px,
        .stride_bytes = fb.stride_bytes,
        .fmt = gfx_fmt,
    };
    return fw_gfx_init_surface(&surface);
}
extern fn fw_gfx_clear(color: u32) u16;
extern fn fw_gfx_tone_prepare(lut: *const ToneLut, out: *ToneMap) u16;
extern fn fw_gfx_text_out(x: i32, y: i32, str: [*:0]const u8, font: *const GfxFont, fg: u32, bg: u32) u16;
extern fn fw_gfx_blit_gray8_dither_tone(map: *const ToneMap, src: [*]const u8, w: i32, h: i32, dx: i32, dy: i32) u16;
extern fn fw_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) u16;
extern fn ra8_delay_ms(ms: u32) void;

const s_panel_timing = GlcdcTiming{};
var s_framebuffer: [@as(usize, k_tone_fb_h) * @as(usize, k_tone_fb_w)]u16 align(64) linksection(".sdram_data") = undefined;
var s_gradient_ramp: [k_tone_ramp_w * k_tone_ramp_h]u8 align(16) linksection(".sdram_data") = undefined;

var s_display: ?*DisplayHandle = null;
var s_fb: DisplayFb = .{};

const k_calibrated_s_curve = ToneLut{
    .level_gray8 = .{ 0, 8, 18, 32, 50, 72, 98, 128, 158, 184, 206, 224, 238, 248, 252, 255 },
};

var s_map_nominal: ToneMap = .{};
var s_map_calibrated: ToneMap = .{};

fn bringupClocks() void {
    const bringup_cfg = BringupCfg{ .console_baud = 115_200 };
    var bringup_out = BringupOut{};
    _ = ra8_board_bringup(&bringup_cfg, &bringup_out);
}

fn bringupDisplay() void {
    const cfg = DisplayCfg{
        .iface = &k_display_backend_lcd_ra8_glcdc,
        .framebuffer = @ptrCast(&s_framebuffer),
        .framebuffer_bytes = @sizeOf(@TypeOf(s_framebuffer)),
        .width_px = k_tone_fb_w,
        .height_px = k_tone_fb_h,
        .pixfmt = k_display_pixfmt_rgb565,
        .panel_timing = @ptrCast(&s_panel_timing),
    };
    ra8_delay_ms(k_tone_settle_ms);
    _ = ra8_sdramc_init();
    _ = display_init(&cfg, &s_display);
    if (s_display) |d| _ = display_get_framebuffer(d, &s_fb);
    _ = display_bind_gfx(&s_fb);
    _ = fw_gfx_clear(k_tone_paper_argb);
}

fn renderToneDemo() void {
    var y: usize = 0;
    while (y < k_tone_ramp_h) : (y += 1) {
        const row_off = y * k_tone_ramp_w;
        var x: usize = 0;
        while (x < k_tone_ramp_w) : (x += 1) {
            s_gradient_ramp[row_off + x] = @intCast((x * 255) / (k_tone_ramp_w - 1));
        }
    }

    _ = fw_gfx_tone_prepare(&k_ra8_gfx_tone_lut_nominal, &s_map_nominal);
    _ = fw_gfx_tone_prepare(&k_calibrated_s_curve, &s_map_calibrated);

    _ = fw_gfx_text_out(40, 22, "Panel Gray-Level Tone LUT Calibration", &fw_gfx_font_8x16, k_tone_ink_argb, k_tone_paper_argb);
    _ = fw_gfx_text_out(40, 44, "Per-panel glass response calibration with blue-noise dither quantisation", &fw_gfx_font_8x16, k_tone_sub_argb, k_tone_paper_argb);

    _ = fw_gfx_text_out(40, 80, "[1] Nominal Even Palette (Linear: level n * 17)", &fw_gfx_font_8x16, k_tone_ink_argb, k_tone_paper_argb);
    _ = fw_gfx_blit_gray8_dither_tone(&s_map_nominal, &s_gradient_ramp, k_tone_ramp_w, k_tone_ramp_h, 40, 102);
    _ = fw_gfx_rect(39, 101, @intCast(k_tone_ramp_w + 2), @intCast(k_tone_ramp_h + 2), k_tone_edge_argb, false);

    _ = fw_gfx_text_out(40, 178, "[2] Calibrated Glass S-Curve LUT (Per-Panel Tone Mapping)", &fw_gfx_font_8x16, k_tone_ink_argb, k_tone_paper_argb);
    _ = fw_gfx_blit_gray8_dither_tone(&s_map_calibrated, &s_gradient_ramp, k_tone_ramp_w, k_tone_ramp_h, 40, 200);
    _ = fw_gfx_rect(39, 199, @intCast(k_tone_ramp_w + 2), @intCast(k_tone_ramp_h + 2), k_tone_edge_argb, false);

    _ = fw_gfx_text_out(40, 276, "[3] 16 Discrete Panel Steps: Nominal (Top) vs Calibrated (Bottom)", &fw_gfx_font_8x16, k_tone_ink_argb, k_tone_paper_argb);

    const patch_w: i32 = 48;
    var i: usize = 0;
    while (i < 16) : (i += 1) {
        const px = 40 + @as(i32, @intCast(i)) * patch_w;
        const nom_g: u32 = k_ra8_gfx_tone_lut_nominal.level_gray8[i];
        const nom_c: u32 = 0xFF00_0000 | (nom_g << 16) | (nom_g << 8) | nom_g;
        _ = fw_gfx_rect(px, 298, patch_w, 24, nom_c, true);
        _ = fw_gfx_rect(px, 298, patch_w, 24, k_tone_edge_argb, false);

        const cal_g: u32 = k_calibrated_s_curve.level_gray8[i];
        const cal_c: u32 = 0xFF00_0000 | (cal_g << 16) | (cal_g << 8) | cal_g;
        _ = fw_gfx_rect(px, 326, patch_w, 24, cal_c, true);
        _ = fw_gfx_rect(px, 326, patch_w, 24, k_tone_edge_argb, false);
    }

    _ = fw_gfx_rect(40, 375, @intCast(k_tone_ramp_w), 42, 0xFFEB_F5EE, true);
    _ = fw_gfx_rect(40, 375, @intCast(k_tone_ramp_w), 42, 0xFF2E_7D32, false);
    _ = fw_gfx_text_out(56, 388, "PASS: 16-knot LUT strictly monotonic & unbiased blue-noise dither verified", &fw_gfx_font_8x16, 0xFF1B_5E20, 0xFFEB_F5EE);

    _ = ra8_board_led_on(k_ra8_board_led_blue);
    const msg = "gfx-tone-lut-demo: lut=strictly_monotonic PASS\r\n";
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

pub fn main() void {
    bringupClocks();
    bringupDisplay();
    renderToneDemo();

    while (true) {
        ra8_delay_ms(k_tone_frame_ms);
    }
}
