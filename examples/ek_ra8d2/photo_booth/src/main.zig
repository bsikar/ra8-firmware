//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! EK-RA8D2 Photo Booth standalone application (video, photo,
//! and real-time effects using fw_ov5640, fw_camera, fw_camera_io,
//! ra8_display_pal, and fw_gfx).

const std = @import("std");
const effects = @import("effects.zig");
const booth = @import("booth_state.zig");

pub const panic = std.debug.no_panic;

const k_ra8_ok: u16 = 0;
const k_ra8_ov5640_mode_vga_uyvy: u8 = 0;
const k_ra8_camera_format_uyvy422: u8 = 1;
const k_ra8_board_sw1: u8 = 0;
const k_ra8_board_sw2: u8 = 1;
const k_ra8_board_led_blue: u8 = 0;
const k_ra8_board_led_red: u8 = 2;
const k_ra8_board_bringup_led1: u32 = 1;
const k_ra8_board_bringup_led3: u32 = 4;

const k_disp_w: u16 = 1024;
const k_disp_h: u16 = 600;
const k_disp_pixfmt_rgb565: u8 = 0;
const k_gfx_fmt_rgb565: u8 = 2;
const k_refresh_fast: u8 = 0;

const k_preview_x: usize = 192;
const k_preview_y: usize = 84;
const k_preview_w: u16 = 640;
const k_preview_h: u16 = 480;

const k_jpeg_w: u16 = 320;
const k_jpeg_h: u16 = 240;
const k_jpeg_quality: u8 = 75;
const k_jpeg_ws_bytes: usize = @as(usize, k_jpeg_w) * @as(usize, k_jpeg_h) * 3;
const k_jpeg_out_cap: usize = 96 * 1024;

const k_cam_xclk_hz: u32 = 24_000_000;
const k_cam_line_bytes: u16 = 1280;
const k_cam_bpp: u8 = 2;
const k_cam_poll_ms: u32 = 5;
const k_cam_poll_tries: u32 = 800;
const k_frame_delay_ms: u32 = 33;

const k_color_bg: u32 = 0x0014_1820;
const k_color_hdr: u32 = 0x0022_2A36;
const k_color_fg: u32 = 0x00F4_F6FA;
const k_color_accent: u32 = 0x003B_82F6;
const k_color_rec: u32 = 0x00E1_1D48;

const BringupCfg = extern struct { console_baud: u32 = 0, leds_mask: u32 = 0, enable_interrupts: bool = false };
const BringupOut = extern struct { cpuclk0_hz: u32 = 0, pclka_hz: u32 = 0 };
const I2cBusOps = extern struct { write: ?*const anyopaque = null, read: ?*const anyopaque = null, transfer: ?*const anyopaque = null, ctx: ?*anyopaque = null };
const Ov5640Bus = extern struct { read_reg: ?*const anyopaque = null, write_reg: ?*const anyopaque = null, delay_ms: ?*const anyopaque = null, ctx: ?*anyopaque = null };
const Ov5640Dev = extern struct { bus: Ov5640Bus = .{}, address: u8 = 0, initialized: bool = false };
const Ov5640I2cCtx = extern struct { bus: I2cBusOps = .{} };
const CamSource = extern struct { iface: ?*const anyopaque = null, ctx: ?*anyopaque = null };
const CamCodec = extern struct { iface: ?*const anyopaque = null, ctx: ?*anyopaque = null };
const CamSourceInfo = extern struct { frame_bytes_max: u32 = 0, stride_bytes: u32 = 0, width: u16 = 0, height: u16 = 0, format: u8 = 0 };
const CamBuffer = extern struct { data: ?[*]u8 = null, capacity: u32 = 0 };
const CamFrame = extern struct { data: ?[*]const u8 = null, bytes: u32 = 0, stride_bytes: u32 = 0, width: u16 = 0, height: u16 = 0, format: u8 = 0 };
const CeuEdgeInfo = extern struct { data: u8 = 0, hsync: u8 = 0, vsync: u8 = 0, field: u8 = 0 };
const CeuByteSwap = extern struct { swap_8_bit: bool = false, swap_16_bit: bool = false, swap_32_bit: bool = false };
const CeuScale = extern struct { h_mantissa: u16 = 0, h_fraction: u16 = 0, v_mantissa: u16 = 0, v_fraction: u16 = 0, h_output_clip: u16 = 0, v_output_clip: u16 = 0 };
const CeuConfig = extern struct {
    width_px: u16 = 0,
    height_px: u16 = 0,
    x_start_px: u16 = 0,
    y_start_px: u16 = 0,
    x_capture_px: u16 = 0,
    y_capture_lines: u16 = 0,
    dst_stride: u16 = 0,
    frame_drop: u8 = 0,
    bytes_per_pixel: u8 = 0,
    interrupts: u32 = 0,
    capture_format: u8 = 0,
    capture_mode: u8 = 0,
    data_bus: u8 = 0,
    hsync_polarity: u8 = 0,
    vsync_polarity: u8 = 0,
    field_polarity: u8 = 0,
    input_order: u8 = 0,
    output_format: u8 = 0,
    burst_mode: u8 = 0,
    first_field: u8 = 0,
    edge: CeuEdgeInfo = .{},
    byte_swap: CeuByteSwap = .{},
    scale: CeuScale = .{},
    interlace: bool = false,
    one_field_only: bool = false,
    bundle_write: bool = false,
    low_pass_filter: bool = false,
    image_area_size: u32 = 0,
};
const CamCeuCfg = extern struct { ceu: CeuConfig = .{}, output: CamSourceInfo = .{}, poll_interval_ms: u32 = 0, poll_attempts: u32 = 0 };
comptime {
    if (@sizeOf(CeuConfig) != 60 or @offsetOf(CeuConfig, "scale") != 38 or @offsetOf(CeuConfig, "image_area_size") != 56) @compileError("CeuConfig");
    if (@sizeOf(CamCeuCfg) != 84 or @offsetOf(CamCeuCfg, "output") != 60 or @offsetOf(CamCeuCfg, "poll_attempts") != 80) @compileError("CamCeuCfg");
}
const CamCeuState = extern struct { info: CamSourceInfo = .{}, capture_format: u8 = 0, poll_interval_ms: u32 = 0, poll_attempts: u32 = 0, last_events: u32 = 0, initialized: bool = false };
const JpegSwCfg = extern struct { rgb_workspace: ?[*]u8 = null, rgb_workspace_capacity: u32 = 0, output_width: u16 = 0, output_height: u16 = 0, quality: u8 = 0 };
const JpegSwState = extern struct { cfg: JpegSwCfg = .{} };
const TouchCfg = extern struct { max_points: u8 = 1, irq_pin: u8 = 32 };
const TouchPt = extern struct { x: u16 = 0, y: u16 = 0, event: u8 = 0, id: u8 = 0 };
const DisplayHandle = opaque {};
const DisplayFb = extern struct { pixels: ?*anyopaque = null, width_px: u16 = 0, height_px: u16 = 0, stride_bytes: u32 = 0, pixfmt: u8 = 0 };
const DisplayRect = extern struct { x: u16 = 0, y: u16 = 0, w: u16 = 0, h: u16 = 0 };
const GlcdcTiming = extern struct {
    h_active: u16 = 1024,
    h_front_porch: u16 = 160,
    h_sync_width: u16 = 70,
    h_back_porch: u16 = 160,
    v_active: u16 = 600,
    v_front_porch: u16 = 12,
    v_sync_width: u16 = 10,
    v_back_porch: u16 = 23,
    hsync_active_low: bool = true,
    vsync_active_low: bool = true,
    de_active_low: bool = false,
    pclk_falling_edge: bool = false,
};
const DisplayCfg = extern struct {
    iface: ?*const anyopaque = null,
    framebuffer: ?*anyopaque = null,
    framebuffer_bytes: u32 = 0,
    width_px: u16 = 0,
    height_px: u16 = 0,
    pixfmt: u8 = 0,
    panel_timing: ?*const GlcdcTiming = null,
};
const GfxSurface = extern struct { pixels: ?*anyopaque = null, w: u16 = 0, h: u16 = 0, stride_bytes: u32 = 0, fmt: u8 = 0 };
const GfxFont = extern struct { glyph_data: ?[*]const u8 = null, glyph_width: u8 = 0, glyph_height: u8 = 0, bytes_per_glyph: u8 = 0, first_codepoint: u8 = 0, last_codepoint: u8 = 0 };

extern const k_display_backend_lcd_ra8_glcdc: u8;
extern const fw_gfx_font_8x16: GfxFont;

extern fn ra8_board_bringup(cfg: *const BringupCfg, out: *BringupOut) callconv(.c) u16;
extern fn ra8_delay_ms(ms: u32) callconv(.c) void;
extern fn ra8_sdramc_init() callconv(.c) u16;
extern fn ra8_board_led_on(led: u8) callconv(.c) u16;
extern fn ra8_board_led_toggle(led: u8) callconv(.c) u16;
extern fn ra8_board_sw_init(sw: u8) callconv(.c) u16;
extern fn ra8_board_sw_read(sw: u8, out_pressed: *u8) callconv(.c) u16;
extern fn ra8_board_touch_open(cfg: *const TouchCfg) callconv(.c) u16;
extern fn ra8_touch_read(pts: *TouchPt, max_cnt: u8, got_cnt: *u8) callconv(.c) u16;
extern fn ra8_board_camera_xclk_start(freq: u32) callconv(.c) u16;
extern fn ra8_board_camera_select_parallel() callconv(.c) u16;
extern fn ra8_board_camera_route_parallel_pins() callconv(.c) u16;
extern fn ra8_board_camera_reset() callconv(.c) u16;
extern fn ra8_board_camera_delay_ms(ctx: ?*anyopaque, ms: u32) callconv(.c) void;
extern fn ra8_board_camera_i2c_ops(out: *I2cBusOps) callconv(.c) u16;
extern fn ra8_board_glcdc_init(fmt: u8) callconv(.c) u16;
extern fn ra8_pin_validator_release(pin: u16) callconv(.c) u16;
extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u16;
extern fn fw_ov5640_bind_i2c(dev: *Ov5640Dev, ctx: *Ov5640I2cCtx, ops: *const I2cBusOps, delay_fn: *const fn (?*anyopaque, u32) callconv(.c) void) callconv(.c) u16;
extern fn fw_ov5640_probe(dev: *Ov5640Dev, out_id: *u16) callconv(.c) u16;
extern fn fw_ov5640_configure(dev: *Ov5640Dev, mode: u8) callconv(.c) u16;
extern fn fw_camera_source_ceu_init(src: *CamSource, st: *CamCeuState, cfg: *const CamCeuCfg) callconv(.c) u16;
extern fn fw_camera_source_capture(src: *CamSource, buf: *const CamBuffer, out: *CamFrame) callconv(.c) u16;
extern fn fw_camera_codec_jpeg_sw_init(codec: *CamCodec, st: *JpegSwState, cfg: *const JpegSwCfg) callconv(.c) u16;
extern fn fw_camera_codec_encode(codec: *CamCodec, frame: *const CamFrame, out_buf: *const CamBuffer, out_frame: *CamFrame) callconv(.c) u16;
extern fn display_init(cfg: *const DisplayCfg, out: *?*DisplayHandle) callconv(.c) u16;
extern fn display_get_framebuffer(d: *const DisplayHandle, out: *DisplayFb) callconv(.c) u16;
extern fn display_flush(d: *const DisplayHandle, rect: DisplayRect, hint: u8) callconv(.c) u16;
extern fn fw_gfx_init_surface(s: *const GfxSurface) callconv(.c) u16;
extern fn fw_gfx_clear(color: u32) callconv(.c) u16;
extern fn fw_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) callconv(.c) u16;
extern fn fw_gfx_text_out(x: i32, y: i32, str: [*:0]const u8, font: *const GfxFont, fg: u32, bg: u32) callconv(.c) u16;

var s_fb_pixels: [@as(usize, k_disp_w) * @as(usize, k_disp_h)]u16 align(64) linksection(".sdram_data") = undefined;
var s_cam_raw: [effects.k_uyvy_frame_bytes]u8 align(32) linksection(".sdram_data") = undefined;
var s_cam_fx: [effects.k_uyvy_frame_bytes]u8 align(32) linksection(".sdram_data") = undefined;
var s_jpeg_ws: [k_jpeg_ws_bytes]u8 align(32) linksection(".sdram_data") = undefined;
var s_jpeg_out: [k_jpeg_out_cap]u8 align(32) linksection(".sdram_data") = undefined;

var s_display: ?*DisplayHandle = null;
var s_fb: DisplayFb = .{};
var s_sensor: Ov5640Dev = .{};
var s_i2c_ctx: Ov5640I2cCtx = .{};
var s_cam_src: CamSource = .{};
var s_cam_state: CamCeuState = .{};
var s_jpeg_codec: CamCodec = .{};
var s_jpeg_state: JpegSwState = .{};
var s_jpeg_ready: bool = false;
var s_booth: booth.BoothState = .{};
var s_panel_timing: GlcdcTiming = .{};
var s_prev_sw1: u8 = 0;
var s_prev_sw2: u8 = 0;

fn puts(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn initPanel() bool {
    if (ra8_sdramc_init() != k_ra8_ok) return false;
    const cfg: DisplayCfg = .{
        .iface = &k_display_backend_lcd_ra8_glcdc,
        .framebuffer = &s_fb_pixels,
        .framebuffer_bytes = @sizeOf(@TypeOf(s_fb_pixels)),
        .width_px = k_disp_w,
        .height_px = k_disp_h,
        .pixfmt = k_disp_pixfmt_rgb565,
        .panel_timing = &s_panel_timing,
    };
    if (display_init(&cfg, &s_display) != k_ra8_ok) return false;
    const disp = s_display orelse return false;
    if (display_get_framebuffer(disp, &s_fb) != k_ra8_ok) return false;
    const surf: GfxSurface = .{ .pixels = s_fb.pixels, .w = s_fb.width_px, .h = s_fb.height_px, .stride_bytes = s_fb.stride_bytes, .fmt = k_gfx_fmt_rgb565 };
    return fw_gfx_init_surface(&surf) == k_ra8_ok;
}

fn initJpegCodec() void {
    const jcfg: JpegSwCfg = .{
        .rgb_workspace = &s_jpeg_ws,
        .rgb_workspace_capacity = k_jpeg_ws_bytes,
        .output_width = k_jpeg_w,
        .output_height = k_jpeg_h,
        .quality = k_jpeg_quality,
    };
    s_jpeg_ready = fw_camera_codec_jpeg_sw_init(&s_jpeg_codec, &s_jpeg_state, &jcfg) == k_ra8_ok;
    if (!s_jpeg_ready) puts("photo_booth: jpeg codec init failed\r\n");
}

const k_ceu_pins = [_]u16{
    (4 << 8) | 0,  (9 << 8) | 2,  (4 << 8) | 5,  (4 << 8) | 6,
    (7 << 8) | 0,  (7 << 8) | 1,  (7 << 8) | 2,  (7 << 8) | 3,
    (11 << 8) | 2, (11 << 8) | 3, (11 << 8) | 4,
};
const k_glcdc_rgb565_out_pins = [_]u16{
    (8 << 8) | 6,  (5 << 8) | 15, (8 << 8) | 7,  (8 << 8) | 5,  (5 << 8) | 13,
    (9 << 8) | 15, (9 << 8) | 14, (9 << 8) | 2,  (9 << 8) | 3,  (9 << 8) | 11,
    (9 << 8) | 10, (9 << 8) | 13, (9 << 8) | 12, (2 << 8) | 7,  (9 << 8) | 4,
    (11 << 8) | 6, (11 << 8) | 7, (11 << 8) | 1, (11 << 8) | 5, (11 << 8) | 3,
    (11 << 8) | 4,
};

fn releasePins(pins: []const u16) void {
    for (pins) |pin| _ = ra8_pin_validator_release(pin);
}

fn probeCamera() bool {
    if (ra8_board_camera_xclk_start(k_cam_xclk_hz) != k_ra8_ok) return false;
    if (ra8_board_camera_select_parallel() != k_ra8_ok) return false;
    ra8_delay_ms(20);
    if (ra8_board_camera_reset() != k_ra8_ok) return false;
    var ops = I2cBusOps{};
    if (ra8_board_camera_i2c_ops(&ops) != k_ra8_ok) return false;
    if (fw_ov5640_bind_i2c(&s_sensor, &s_i2c_ctx, &ops, ra8_board_camera_delay_ms) != k_ra8_ok) return false;
    var chip: u16 = 0;
    if (fw_ov5640_probe(&s_sensor, &chip) != k_ra8_ok) return false;
    if (fw_ov5640_configure(&s_sensor, k_ra8_ov5640_mode_vga_uyvy) != k_ra8_ok) return false;
    releasePins(&k_ceu_pins);
    const routed = ra8_board_camera_route_parallel_pins() == k_ra8_ok;
    const ceu_cfg: CamCeuCfg = .{
        .ceu = .{
            .width_px = effects.k_cam_w,
            .height_px = effects.k_cam_h,
            .x_capture_px = k_cam_line_bytes,
            .y_capture_lines = effects.k_cam_h,
            .dst_stride = k_cam_line_bytes,
            .bytes_per_pixel = k_cam_bpp,
            .capture_format = 1,
            .output_format = 1,
            .byte_swap = .{ .swap_8_bit = false, .swap_16_bit = true, .swap_32_bit = true },
            .scale = .{ .h_output_clip = effects.k_cam_w, .v_output_clip = effects.k_cam_h },
        },
        .output = .{
            .frame_bytes_max = effects.k_uyvy_frame_bytes,
            .stride_bytes = k_cam_line_bytes,
            .width = effects.k_cam_w,
            .height = effects.k_cam_h,
            .format = k_ra8_camera_format_uyvy422,
        },
        .poll_interval_ms = k_cam_poll_ms,
        .poll_attempts = k_cam_poll_tries,
    };
    const ok = routed and (fw_camera_source_ceu_init(&s_cam_src, &s_cam_state, &ceu_cfg) == k_ra8_ok);
    releasePins(&k_glcdc_rgb565_out_pins);
    _ = ra8_board_glcdc_init(2);
    return ok;
}

fn acquireHardwareFrame() u16 {
    if (!s_booth.camera_ready) return 0xFFFF;
    releasePins(&k_ceu_pins);
    var err = ra8_board_camera_route_parallel_pins();
    if (err == k_ra8_ok) {
        const buf = CamBuffer{ .data = &s_cam_raw, .capacity = s_cam_raw.len };
        var frame = CamFrame{};
        err = fw_camera_source_capture(&s_cam_src, &buf, &frame);
    }
    releasePins(&k_glcdc_rgb565_out_pins);
    _ = ra8_board_glcdc_init(2);
    return err;
}

fn acquireRawFrame() void {
    if (acquireHardwareFrame() == k_ra8_ok) return;
    effects.fillTestPatternUyvy(&s_cam_raw, effects.k_cam_w, effects.k_cam_h, effects.k_cam_stride, s_booth.tick_counter);
}

fn fnv1a32(data: []const u8) u32 {
    var h: u32 = 2166136261;
    for (data) |b| {
        h ^= b;
        h *%= 16777619;
    }
    return h;
}

fn runHardwareSelfTest() void {
    const cap_err = acquireHardwareFrame();
    if (cap_err != k_ra8_ok) {
        var ebuf: [64]u8 = undefined;
        const eline = std.fmt.bufPrint(&ebuf, "photo_booth: hw-selftest FAIL capture err=0x{X:0>4}\r\n", .{cap_err}) catch "photo_booth: hw-selftest FAIL capture\r\n";
        puts(eline);
        return;
    }
    var normal_h: u32 = 0;
    var invert_h: u32 = 0;
    var border_h: u32 = 0;
    for (std.meta.tags(effects.Effect)) |fx| {
        effects.applyEffectToUyvy(&s_cam_raw, &s_cam_fx, effects.k_cam_w, effects.k_cam_h, effects.k_cam_stride, fx);
        const h = fnv1a32(&s_cam_fx);
        if (h == 0) {
            puts("photo_booth: hw-selftest FAIL zero-hash\r\n");
            return;
        }
        if (fx == .normal) normal_h = h;
        if (fx == .invert) invert_h = h;
        if (fx == .frame_border) border_h = h;
    }
    if (normal_h == invert_h or normal_h == border_h) {
        puts("photo_booth: hw-selftest FAIL effects-noop\r\n");
        return;
    }
    s_booth.effect = .normal;
    const jpeg_len = encodeCurrentFrame();
    if (jpeg_len <= 4 or jpeg_len > s_jpeg_out.len or s_jpeg_out[0] != 0xFF or s_jpeg_out[1] != 0xD8 or
        s_jpeg_out[jpeg_len - 2] != 0xFF or s_jpeg_out[jpeg_len - 1] != 0xD9)
    {
        puts("photo_booth: hw-selftest FAIL jpeg\r\n");
        return;
    }
    var msg: [96]u8 = undefined;
    const line = std.fmt.bufPrint(&msg, "photo_booth: hw-selftest ov5640=OK fx=8/8 jpeg={d}B PASS\r\n", .{jpeg_len}) catch "photo_booth: hw-selftest PASS\r\n";
    puts(line);
}

fn encodeCurrentFrame() u32 {
    if (!s_jpeg_ready) return 0;
    effects.applyEffectToUyvy(&s_cam_raw, &s_cam_fx, effects.k_cam_w, effects.k_cam_h, effects.k_cam_stride, s_booth.effect);
    const frame: CamFrame = .{
        .data = &s_cam_fx,
        .bytes = effects.k_uyvy_frame_bytes,
        .stride_bytes = effects.k_cam_stride,
        .width = effects.k_cam_w,
        .height = effects.k_cam_h,
        .format = k_ra8_camera_format_uyvy422,
    };
    const out_buf: CamBuffer = .{ .data = &s_jpeg_out, .capacity = k_jpeg_out_cap };
    var encoded = CamFrame{};
    if (fw_camera_codec_encode(&s_jpeg_codec, &frame, &out_buf, &encoded) != k_ra8_ok) return 0;
    return encoded.bytes;
}

fn renderUi() void {
    _ = fw_gfx_clear(k_color_bg);
    _ = fw_gfx_rect(0, 0, k_disp_w, 56, k_color_hdr, true);
    _ = fw_gfx_text_out(24, 20, "PHOTO BOOTH", &fw_gfx_font_8x16, k_color_fg, k_color_hdr);
    _ = fw_gfx_text_out(340, 20, s_booth.mode.label().ptr, &fw_gfx_font_8x16, k_color_accent, k_color_hdr);
    _ = fw_gfx_text_out(460, 20, s_booth.effect.label().ptr, &fw_gfx_font_8x16, k_color_fg, k_color_hdr);
    const state_fg = if (s_booth.run_state == .recording) k_color_rec else k_color_fg;
    _ = fw_gfx_text_out(680, 20, s_booth.run_state.label().ptr, &fw_gfx_font_8x16, state_fg, k_color_hdr);

    const vp_offset = k_preview_y * @as(usize, k_disp_w) + k_preview_x;
    effects.renderUyvyToRgb565(&s_cam_raw, effects.k_cam_w, effects.k_cam_h, effects.k_cam_stride, s_fb_pixels[vp_offset..], k_preview_w, k_preview_h, k_disp_w, s_booth.effect);

    if (s_display) |d| {
        const rect: DisplayRect = .{ .x = 0, .y = 0, .w = k_disp_w, .h = k_disp_h };
        _ = display_flush(d, rect, k_refresh_fast);
    }
}

fn pollInputs() booth.InputEvent {
    var sw1: u8 = 0;
    var sw2: u8 = 0;
    _ = ra8_board_sw_read(k_ra8_board_sw1, &sw1);
    _ = ra8_board_sw_read(k_ra8_board_sw2, &sw2);
    const r1 = sw1 != 0 and s_prev_sw1 == 0;
    const r2 = sw2 != 0 and s_prev_sw2 == 0;
    s_prev_sw1 = sw1;
    s_prev_sw2 = sw2;
    if (r1 and r2) return .toggle_mode;
    if (r1) return .next_effect;
    if (r2) return .shutter;
    var pt: TouchPt = .{};
    var got: u8 = 0;
    if (ra8_touch_read(&pt, 1, &got) == k_ra8_ok and got > 0) {
        if (pt.y < 80 and pt.x < 340) return .next_effect;
        if (pt.y < 80 and pt.x >= 680) return .toggle_mode;
        return .shutter;
    }
    return .none;
}

pub fn main() void {
    const bcfg: BringupCfg = .{ .console_baud = 115_200, .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led3, .enable_interrupts = true };
    var bout: BringupOut = .{};
    _ = ra8_board_bringup(&bcfg, &bout);
    puts("photo_booth: boot\r\n");

    if (!initPanel()) {
        _ = ra8_board_led_on(k_ra8_board_led_red);
        while (true) asm volatile ("wfi");
    }
    initJpegCodec();
    _ = ra8_board_sw_init(k_ra8_board_sw1);
    _ = ra8_board_sw_init(k_ra8_board_sw2);
    const tcfg: TouchCfg = .{};
    _ = ra8_board_touch_open(&tcfg);
    s_booth.camera_ready = probeCamera();
    puts(if (s_booth.camera_ready) "photo_booth: OV5640/CEU ready\r\n" else "photo_booth: sensor absent, pattern preview active\r\n");
    if (s_booth.camera_ready) runHardwareSelfTest();

    while (true) {
        const ev = pollInputs();
        var act = s_booth.handleInput(ev);
        if (act == .none) act = s_booth.handleInput(.tick);
        acquireRawFrame();
        if (act == .capture_photo) {
            s_booth.recordEncodedPhoto(encodeCurrentFrame());
            puts("photo_booth: photo captured\r\n");
        } else if (act == .record_video_frame) {
            s_booth.recordEncodedVideoFrame(encodeCurrentFrame());
        }
        renderUi();
        _ = ra8_board_led_toggle(k_ra8_board_led_blue);
        ra8_delay_ms(k_frame_delay_ms);
    }
}
