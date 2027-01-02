//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! EK-RA8D2 Photo Booth standalone application (video, photo,
//! and real-time effects using fw_ov5640, fw_camera, fw_camera_io,
//! ra8_display_pal, and fw_gfx).

const std = @import("std");
const hal = @import("ra8_hal");
const ext_ic = @import("ra8_ext_ic");
const board = @import("ra8_board");
const core = @import("fw_core");
const fw_gfx = @import("fw_gfx");
const display_pal = @import("ra8_display_pal");
const camera = @import("fw_camera");
const ov5640 = @import("fw_ov5640");
const effects = @import("effects.zig");
const booth = @import("booth_state.zig");
const cam_types = @import("example_helpers").c6_cam_types;

pub const panic = std.debug.no_panic;

const ra8_ok: u16 = 0;
const ra8_ov5640_mode_vga_uyvy: u8 = 0;
const ra8_camera_format_uyvy422: u8 = 1;
const ra8_board_sw1: u8 = 0;
const ra8_board_sw2: u8 = 1;
const ra8_board_led_blue: u8 = 0;
const ra8_board_led_red: u8 = 2;
const ra8_board_bringup_led1: u32 = 1;
const ra8_board_bringup_led3: u32 = 4;

const disp_w: u16 = 1024;
const disp_h: u16 = 600;
const disp_pixfmt_rgb565: u8 = 0;
const gfx_fmt_rgb565: u8 = 2;
const refresh_fast: u8 = 0;

const preview_x: usize = 192;
const preview_y: usize = 84;
const preview_w: u16 = 640;
const preview_h: u16 = 480;

const jpeg_w: u16 = 320;
const jpeg_h: u16 = 240;
const jpeg_quality: u8 = 75;
const jpeg_ws_bytes: usize = @as(usize, jpeg_w) * @as(usize, jpeg_h) * 3;
const jpeg_out_cap: usize = 96 * 1024;

const cam_xclk_hz: u32 = 24_000_000;
const cam_line_bytes: u16 = 1280;
const cam_bpp: u8 = 2;
const cam_poll_ms: u32 = 5;
const cam_poll_tries: u32 = 800;
const frame_delay_ms: u32 = 33;

const color_bg: u32 = 0x0014_1820;
const color_hdr: u32 = 0x0022_2A36;
const color_fg: u32 = 0x00F4_F6FA;
const color_accent: u32 = 0x003B_82F6;
const color_rec: u32 = 0x00E1_1D48;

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

const display_backend_lcd_ra8_glcdc_val = display_pal.backend_lcd_ra8_glcdc;
const fw_gfx_font_8x16 = fw_gfx.font.font_8x16;

const ra8_delay_ms = core.time.delayMs;

var fb_pixels: [@as(usize, disp_w) * @as(usize, disp_h)]u16 align(64) linksection(".sdram_data") = undefined;
var cam_raw: [effects.uyvy_frame_bytes]u8 align(32) linksection(".sdram_data") = undefined;
var cam_fx: [effects.uyvy_frame_bytes]u8 align(32) linksection(".sdram_data") = undefined;
var jpeg_ws: [jpeg_ws_bytes]u8 align(32) linksection(".sdram_data") = undefined;
var jpeg_out: [jpeg_out_cap]u8 align(32) linksection(".sdram_data") = undefined;

var display: ?*DisplayHandle = null;
var fb: DisplayFb = .{};
var sensor: Ov5640Dev = .{};
var i2c_ctx: Ov5640I2cCtx = .{};
var cam_src: CamSource = .{};
var cam_state: CamCeuState = .{};
var jpeg_codec: CamCodec = .{};
var jpeg_state: JpegSwState = .{};
var jpeg_ready: bool = false;
var booth_val: booth.BoothState = .{};
var panel_timing_val: GlcdcTiming = .{};
var prev_sw1: u8 = 0;
var prev_sw2: u8 = 0;

fn puts(msg: []const u8) void {
    _ = board.abi.ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn initPanel() bool {
    if (hal.sdramc.init() != ra8_ok) return false;
    const cfg: DisplayCfg = .{
        .iface = &display_backend_lcd_ra8_glcdc_val,
        .framebuffer = &fb_pixels,
        .framebuffer_bytes = @sizeOf(@TypeOf(fb_pixels)),
        .width_px = disp_w,
        .height_px = disp_h,
        .pixfmt = disp_pixfmt_rgb565,
        .panel_timing = &panel_timing_val,
    };
    display_pal.lcd.setBoardHooks(display_pal.lcd.LcdBoardHooks.fromStateless(
        board.abi.ra8_board_lcd_panel_power_on,
        board.abi.ra8_board_glcdc_init,
    ));
    if (display_pal.abi.display_init(@ptrCast(@alignCast(&cfg)), @ptrCast(&display)) != ra8_ok) return false;
    const disp = display orelse return false;
    if (display_pal.abi.display_get_framebuffer(@ptrCast(@alignCast(disp)), @ptrCast(@alignCast(&fb))) != ra8_ok) return false;
    const surf: GfxSurface = .{ .pixels = fb.pixels, .w = fb.width_px, .h = fb.height_px, .stride_bytes = fb.stride_bytes, .fmt = gfx_fmt_rgb565 };
    return fw_gfx.abi.fw_gfx_init_surface(&surf) == ra8_ok;
}

fn initJpegCodec() void {
    const jcfg: JpegSwCfg = .{
        .rgb_workspace = &jpeg_ws,
        .rgb_workspace_capacity = jpeg_ws_bytes,
        .output_width = jpeg_w,
        .output_height = jpeg_h,
        .quality = jpeg_quality,
    };
    jpeg_ready = camera.fw_camera_codec_jpeg_sw_init(@ptrCast(&jpeg_codec), @ptrCast(&jpeg_state), @ptrCast(&jcfg)) == ra8_ok;
    if (!jpeg_ready) puts("photo_booth: jpeg codec init failed\r\n");
}

const ceu_pins = [_]u16{
    (4 << 8) | 0,  (9 << 8) | 2,  (4 << 8) | 5,  (4 << 8) | 6,
    (7 << 8) | 0,  (7 << 8) | 1,  (7 << 8) | 2,  (7 << 8) | 3,
    (11 << 8) | 2, (11 << 8) | 3, (11 << 8) | 4,
};
const glcdc_rgb565_out_pins = [_]u16{
    (8 << 8) | 6,  (5 << 8) | 15, (8 << 8) | 7,  (8 << 8) | 5,  (5 << 8) | 13,
    (9 << 8) | 15, (9 << 8) | 14, (9 << 8) | 2,  (9 << 8) | 3,  (9 << 8) | 11,
    (9 << 8) | 10, (9 << 8) | 13, (9 << 8) | 12, (2 << 8) | 7,  (9 << 8) | 4,
    (11 << 8) | 6, (11 << 8) | 7, (11 << 8) | 1, (11 << 8) | 5, (11 << 8) | 3,
    (11 << 8) | 4,
};

fn releasePins(pins: []const u16) void {
    for (pins) |pin| _ = core.pin_validator.release(pin);
}

fn probeCamera() bool {
    if (board.camera.xclkStart(cam_xclk_hz) != ra8_ok) return false;
    if (board.camera.selectParallel() != ra8_ok) return false;
    ra8_delay_ms(20);
    if (board.camera.reset() != ra8_ok) return false;
    var ops = I2cBusOps{};
    if (board.camera.i2cOps(&ops) != ra8_ok) return false;
    if (ov5640.bindI2c(@ptrCast(&sensor), @ptrCast(&i2c_ctx), @ptrCast(&ops), cam_types.cameraDelayMs) != ra8_ok) return false;
    var chip: u16 = 0;
    if (ov5640.probe(@ptrCast(&sensor), &chip) != ra8_ok) return false;
    if (ov5640.configure(@ptrCast(&sensor), ra8_ov5640_mode_vga_uyvy) != ra8_ok) return false;
    releasePins(&ceu_pins);
    const routed = board.camera.routeParallelPins() == ra8_ok;
    const ceu_cfg: CamCeuCfg = .{
        .ceu = .{
            .width_px = effects.cam_w,
            .height_px = effects.cam_h,
            .x_capture_px = cam_line_bytes,
            .y_capture_lines = effects.cam_h,
            .dst_stride = cam_line_bytes,
            .bytes_per_pixel = cam_bpp,
            .capture_format = 1,
            .output_format = 1,
            .byte_swap = .{ .swap_8_bit = false, .swap_16_bit = true, .swap_32_bit = true },
            .scale = .{ .h_output_clip = effects.cam_w, .v_output_clip = effects.cam_h },
        },
        .output = .{
            .frame_bytes_max = effects.uyvy_frame_bytes,
            .stride_bytes = cam_line_bytes,
            .width = effects.cam_w,
            .height = effects.cam_h,
            .format = ra8_camera_format_uyvy422,
        },
        .poll_interval_ms = cam_poll_ms,
        .poll_attempts = cam_poll_tries,
    };
    const ok = routed and (hal.camera.sourceCeuInit(@ptrCast(&cam_src), @ptrCast(&cam_state), @ptrCast(&ceu_cfg)) == ra8_ok);
    releasePins(&glcdc_rgb565_out_pins);
    _ = board.abi.ra8_board_glcdc_init(2);
    return ok;
}

fn acquireHardwareFrame() u16 {
    if (!booth_val.camera_ready) return 0xFFFF;
    releasePins(&ceu_pins);
    var err = board.camera.routeParallelPins();
    if (err == ra8_ok) {
        const buf = CamBuffer{ .data = &cam_raw, .capacity = cam_raw.len };
        var frame = CamFrame{};
        err = camera.fw_camera_source_capture(@ptrCast(&cam_src), @ptrCast(&buf), @ptrCast(&frame));
    }
    releasePins(&glcdc_rgb565_out_pins);
    _ = board.abi.ra8_board_glcdc_init(2);
    return err;
}

fn acquireRawFrame() void {
    if (acquireHardwareFrame() == ra8_ok) return;
    effects.fillTestPatternUyvy(&cam_raw, effects.cam_w, effects.cam_h, effects.cam_stride, booth_val.tick_counter);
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
    if (cap_err != ra8_ok) {
        var ebuf: [64]u8 = undefined;
        const eline = std.fmt.bufPrint(&ebuf, "photo_booth: hw-selftest FAIL capture err=0x{X:0>4}\r\n", .{cap_err}) catch "photo_booth: hw-selftest FAIL capture\r\n";
        puts(eline);
        return;
    }
    var normal_h: u32 = 0;
    var invert_h: u32 = 0;
    var border_h: u32 = 0;
    for (std.meta.tags(effects.Effect)) |fx| {
        effects.applyEffectToUyvy(&cam_raw, &cam_fx, effects.cam_w, effects.cam_h, effects.cam_stride, fx);
        const h = fnv1a32(&cam_fx);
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
    booth_val.effect = .normal;
    const jpeg_len = encodeCurrentFrame();
    if (jpeg_len <= 4 or jpeg_len > jpeg_out.len or jpeg_out[0] != 0xFF or jpeg_out[1] != 0xD8 or
        jpeg_out[jpeg_len - 2] != 0xFF or jpeg_out[jpeg_len - 1] != 0xD9)
    {
        puts("photo_booth: hw-selftest FAIL jpeg\r\n");
        return;
    }
    var msg: [96]u8 = undefined;
    const line = std.fmt.bufPrint(&msg, "photo_booth: hw-selftest ov5640=OK fx=8/8 jpeg={d}B PASS\r\n", .{jpeg_len}) catch "photo_booth: hw-selftest PASS\r\n";
    puts(line);
}

fn encodeCurrentFrame() u32 {
    if (!jpeg_ready) return 0;
    effects.applyEffectToUyvy(&cam_raw, &cam_fx, effects.cam_w, effects.cam_h, effects.cam_stride, booth_val.effect);
    const frame: CamFrame = .{
        .data = &cam_fx,
        .bytes = effects.uyvy_frame_bytes,
        .stride_bytes = effects.cam_stride,
        .width = effects.cam_w,
        .height = effects.cam_h,
        .format = ra8_camera_format_uyvy422,
    };
    const out_buf: CamBuffer = .{ .data = &jpeg_out, .capacity = jpeg_out_cap };
    var encoded = CamFrame{};
    if (camera.fw_camera_codec_encode(@ptrCast(&jpeg_codec), @ptrCast(&frame), @ptrCast(&out_buf), @ptrCast(&encoded)) != ra8_ok) return 0;
    return encoded.bytes;
}

fn renderUi() void {
    _ = fw_gfx.abi.fw_gfx_clear(color_bg);
    _ = fw_gfx.abi.fw_gfx_rect(0, 0, disp_w, 56, color_hdr, true);
    _ = fw_gfx.abi.fw_gfx_text_out(24, 20, "PHOTO BOOTH", &fw_gfx_font_8x16, color_fg, color_hdr);
    _ = fw_gfx.abi.fw_gfx_text_out(340, 20, booth_val.mode.label().ptr, &fw_gfx_font_8x16, color_accent, color_hdr);
    _ = fw_gfx.abi.fw_gfx_text_out(460, 20, booth_val.effect.label().ptr, &fw_gfx_font_8x16, color_fg, color_hdr);
    const state_fg = if (booth_val.run_state == .recording) color_rec else color_fg;
    _ = fw_gfx.abi.fw_gfx_text_out(680, 20, booth_val.run_state.label().ptr, &fw_gfx_font_8x16, state_fg, color_hdr);

    const vp_offset = preview_y * @as(usize, disp_w) + preview_x;
    effects.renderUyvyToRgb565(&cam_raw, effects.cam_w, effects.cam_h, effects.cam_stride, fb_pixels[vp_offset..], preview_w, preview_h, disp_w, booth_val.effect);

    if (display) |d| {
        const rect: DisplayRect = .{ .x = 0, .y = 0, .w = disp_w, .h = disp_h };
        _ = display_pal.abi.display_flush(@ptrCast(@alignCast(d)), .{ .x = rect.x, .y = rect.y, .w = rect.w, .h = rect.h }, refresh_fast);
    }
}

fn pollInputs() booth.InputEvent {
    var sw1: u8 = 0;
    var sw2: u8 = 0;
    _ = board.abi.ra8_board_sw_read(ra8_board_sw1, &sw1);
    _ = board.abi.ra8_board_sw_read(ra8_board_sw2, &sw2);
    const r1 = sw1 != 0 and prev_sw1 == 0;
    const r2 = sw2 != 0 and prev_sw2 == 0;
    prev_sw1 = sw1;
    prev_sw2 = sw2;
    if (r1 and r2) return .toggle_mode;
    if (r1) return .next_effect;
    if (r2) return .shutter;
    var pt: TouchPt = .{};
    var got: u8 = 0;
    if (ext_ic.abi.ra8_touch_read(&pt, 1, &got) == ra8_ok and got > 0) {
        if (pt.y < 80 and pt.x < 340) return .next_effect;
        if (pt.y < 80 and pt.x >= 680) return .toggle_mode;
        return .shutter;
    }
    return .none;
}

pub fn main() void {
    const bcfg: BringupCfg = .{ .console_baud = 115_200, .leds_mask = ra8_board_bringup_led1 | ra8_board_bringup_led3, .enable_interrupts = true };
    var bout: BringupOut = .{};
    _ = board.abi.ra8_board_bringup(&bcfg, &bout);
    puts("photo_booth: boot\r\n");

    if (!initPanel()) {
        _ = board.abi.ra8_board_led_on(ra8_board_led_red);
        while (true) asm volatile ("wfi");
    }
    initJpegCodec();
    _ = board.abi.ra8_board_sw_init(ra8_board_sw1);
    _ = board.abi.ra8_board_sw_init(ra8_board_sw2);
    const tcfg: TouchCfg = .{};
    _ = board.abi.ra8_board_touch_open(&tcfg);
    booth_val.camera_ready = probeCamera();
    puts(if (booth_val.camera_ready) "photo_booth: OV5640/CEU ready\r\n" else "photo_booth: sensor absent, pattern preview active\r\n");
    if (booth_val.camera_ready) runHardwareSelfTest();

    while (true) {
        const ev = pollInputs();
        var act = booth_val.handleInput(ev);
        if (act == .none) act = booth_val.handleInput(.tick);
        acquireRawFrame();
        if (act == .capture_photo) {
            booth_val.recordEncodedPhoto(encodeCurrentFrame());
            puts("photo_booth: photo captured\r\n");
        } else if (act == .record_video_frame) {
            booth_val.recordEncodedVideoFrame(encodeCurrentFrame());
        }
        renderUi();
        _ = board.abi.ra8_board_led_toggle(ra8_board_led_blue);
        ra8_delay_ms(frame_delay_ms);
    }
}
