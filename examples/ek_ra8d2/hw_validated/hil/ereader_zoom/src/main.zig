//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Tile-backed zoom reader demo (main entry).

const std = @import("std");

comptime {
    _ = @import("ez_scene.zig");
}

pub const panic = std.debug.no_panic;

const k_ez_uart_baud: u32 = 115_200;
const k_ez_settle_ms: u32 = 500;
const k_ez_frame_ms: u32 = 25;
const k_ez_led_every: u32 = 16;
const k_ez_touch_max_points: u8 = 1;
const k_ra8_touch_irq_pin_unset: u8 = 32;

const k_ez_fb_w: u16 = 1024;
const k_ez_fb_h: u16 = 600;
const k_ez_page_w: u32 = 4096;
const k_ez_page_h: u32 = 3072;
const k_ez_tile_edge: u32 = 256;
const k_ez_cell_bytes: usize = k_ez_tile_edge * k_ez_tile_edge;
const k_ez_cells: usize = (6 + 1) * (4 + 1);
const k_ez_buckets: usize = 64;
const k_ez_row_bytes: usize = 1024;
const k_ez_strip_bytes: usize = 1024 * 16;
const k_ez_packed_bytes: usize = (1024 * 16) / 2;

const k_ez_hex_nibbles: usize = 8;
const k_ez_dec_ten: usize = 10;

const k_ra8_ok: c_int = 0;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_bringup_led3: u32 = 0x4;
const k_ra8_board_led_blue: u8 = 0;
const k_ra8_board_led_red: u8 = 2;
const k_display_pixfmt_rgb565: u8 = 0;
const k_display_refresh_fast: u8 = 0;
const k_display_refresh_quality: u8 = 1;
const k_ra8_gfx_format_rgb565: u8 = 2;

const Ra8BoardBringupCfg = extern struct {
    console_baud: u32 = 0,
    leds_mask: u32 = 0,
    enable_interrupts: bool = false,
};
const Ra8BoardBringupOut = extern struct {
    cpuclk0_hz: u32 = 0,
    pclka_hz: u32 = 0,
};
const Ra8BoardTouchCfg = extern struct {
    max_points: u8 = 0,
    irq_pin: u8 = 0,
};
const Ra8TouchPoint = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    track_id: u8 = 0,
    pressure: u8 = 0,
};
const Ra8GlcdcTiming = extern struct {
    h_active: u16,
    h_front: u16,
    h_back: u16,
    h_sync: u16,
    v_active: u16,
    v_front: u16,
    v_back: u16,
    v_sync: u16,
};
const DisplayCfg = extern struct {
    iface: *const anyopaque,
    framebuffer: ?*anyopaque,
    framebuffer_bytes: u32,
    width_px: u16,
    height_px: u16,
    pixfmt: u8,
    panel_timing: ?*const anyopaque,
};
const DisplayFb = extern struct {
    pixels: ?*anyopaque = null,
    width_px: u16 = 0,
    height_px: u16 = 0,
    stride_bytes: u32 = 0,
    pixfmt: u8 = 0,
};
const DisplayRect = extern struct {
    x: u16 = 0,
    y: u16 = 0,
    w: u16 = 0,
    h: u16 = 0,
};
const Ra8GfxSurface = extern struct {
    pixels: ?*anyopaque,
    w: u16,
    h: u16,
    stride_bytes: u32,
    fmt: u8,
};
const Ra8UiRect = extern struct {
    x: i32 = 0,
    y: i32 = 0,
    w: i32 = 0,
    h: i32 = 0,
};
const Ra8TileKey = extern struct { raw: [12]u8 align(4) };
const Ra8TileDims = extern struct { raw: [4]u8 align(2) };
const Ra8KeycacheCell = extern struct { raw: [16]u8 align(4) };

// Verified cortex-m85 ABI: sizeof(ez_scene_t) == 348, align == 4.
const EzScene = extern struct { raw: [348]u8 align(4) };

const EzSceneCfg = extern struct {
    fb: *anyopaque,
    fb_bytes: u32,
    fb_w: i32,
    fb_h: i32,
    cell_mem: [*]u8,
    meta: [*]Ra8KeycacheCell,
    keys: [*]Ra8TileKey,
    dims: [*]Ra8TileDims,
    buckets: [*]i32,
    row: [*]u8,
    strip: [*]u8,
    @"packed": [*]u8,
};

const EzPresent = extern struct {
    rect: Ra8UiRect = .{},
    quality: bool = false,
    present: bool = false,
};

const EzSelftest = extern struct {
    crc_1x: u32 = 0,
    crc_pan: u32 = 0,
    crc_2x: u32 = 0,
    crc_lens: u32 = 0,
    hits: u32 = 0,
    misses: u32 = 0,
    evictions: u32 = 0,
    warmed: u16 = 0,
};

extern const k_display_backend_lcd_ra8_glcdc: u8;

inline fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) c_int {
    const Abi = struct {
        extern fn ra8_board_bringup(cfg: *const Ra8BoardBringupCfg, out: *Ra8BoardBringupOut) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_bringup(cfg, out));
}
inline fn ra8_board_uart_console_write(data: [*]const u8, len: usize) c_int {
    const Abi = struct {
        extern fn ra8_board_uart_console_write(data: [*]const u8, len: usize) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_uart_console_write(data, len));
}
inline fn ra8_board_led_on(led: u8) c_int {
    const Abi = struct {
        extern fn ra8_board_led_on(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_on(led));
}
inline fn ra8_board_led_toggle(led: u8) c_int {
    const Abi = struct {
        extern fn ra8_board_led_toggle(led: u8) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_led_toggle(led));
}
inline fn ra8_board_touch_open(cfg: *const Ra8BoardTouchCfg) c_int {
    const Abi = struct {
        extern fn ra8_board_touch_open(cfg: *const Ra8BoardTouchCfg) callconv(.c) u32;
    };
    return @intCast(Abi.ra8_board_touch_open(cfg));
}
extern fn ra8_delay_ms(ms: u32) void;
extern fn ra8_time_ms() u32;
inline fn ra8_sdramc_init() c_int {
    const Abi = struct {
        extern fn ra8_sdramc_init() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sdramc_init());
}
inline fn ra8_touch_read(out_points: *Ra8TouchPoint, max_count: u8, got_count: *u8) c_int {
    const Abi = struct {
        extern fn ra8_touch_read(out_points: *Ra8TouchPoint, max_count: u8, got_count: *u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_touch_read(out_points, max_count, got_count));
}
inline fn display_init(cfg: *const DisplayCfg, out_handle: *?*anyopaque) c_int {
    const Abi = struct {
        extern fn display_init(cfg: *const DisplayCfg, out_handle: *?*anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.display_init(cfg, out_handle));
}
inline fn display_get_framebuffer(d: *const anyopaque, out: *DisplayFb) c_int {
    const Abi = struct {
        extern fn display_get_framebuffer(d: *const anyopaque, out: *DisplayFb) callconv(.c) u16;
    };
    return @intCast(Abi.display_get_framebuffer(d, out));
}
inline fn display_flush(d: *const anyopaque, rect: DisplayRect, hint: u8) c_int {
    const Abi = struct {
        extern fn display_flush(d: *const anyopaque, rect: DisplayRect, hint: u8) callconv(.c) u16;
    };
    return @intCast(Abi.display_flush(d, rect, hint));
}
inline fn fw_gfx_init_surface(s: *const Ra8GfxSurface) c_int {
    const Abi = struct {
        extern fn fw_gfx_init_surface(s: *const Ra8GfxSurface) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_init_surface(s));
}

extern fn ez_content_rect(fb_w: i32, fb_h: i32) Ra8UiRect;
extern fn ez_scene_init(s: *EzScene, cfg: *const EzSceneCfg) c_int;
extern fn ez_scene_tap(s: *EzScene, x: i32, y: i32, now_ms: u32) bool;
extern fn ez_scene_render(s: *EzScene) c_int;
extern fn ez_scene_present(s: *EzScene, out: *EzPresent) c_int;
extern fn ez_scene_tick(s: *EzScene, now_ms: u32) bool;
extern fn ez_scene_selftest(s: *EzScene, out: *EzSelftest) c_int;

var s_framebuffer: [@as(usize, k_ez_fb_h) * @as(usize, k_ez_fb_w)]u16 align(64) linksection(".sdram_data") = undefined;
var s_cell_mem: [k_ez_cells * k_ez_cell_bytes]u8 linksection(".sdram_data") = undefined;
var s_meta: [k_ez_cells]Ra8KeycacheCell = undefined;
var s_keys: [k_ez_cells]Ra8TileKey = undefined;
var s_dims: [k_ez_cells]Ra8TileDims = undefined;
var s_buckets: [k_ez_buckets]i32 = undefined;
var s_row: [k_ez_row_bytes]u8 = undefined;
var s_strip: [k_ez_strip_bytes]u8 = undefined;
var s_packed: [k_ez_packed_bytes]u8 = undefined;
var s_display: ?*anyopaque = null;
var s_fb: DisplayFb = .{};
var s_scene: EzScene = undefined;

const s_ra8_panel_ek_ra8d2_timing = Ra8GlcdcTiming{
    .h_active = 1024,
    .h_front = 160,
    .h_back = 160,
    .h_sync = 4,
    .v_active = 600,
    .v_front = 12,
    .v_back = 23,
    .v_sync = 3,
};

const k_ez_display_cfg = DisplayCfg{
    .iface = &k_display_backend_lcd_ra8_glcdc,
    .framebuffer = &s_framebuffer,
    .framebuffer_bytes = @sizeOf(@TypeOf(s_framebuffer)),
    .width_px = k_ez_fb_w,
    .height_px = k_ez_fb_h,
    .pixfmt = k_display_pixfmt_rgb565,
    .panel_timing = &s_ra8_panel_ek_ra8d2_timing,
};

fn ezPrint(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn ezPanicHalt(msg: []const u8) noreturn {
    ezPrint(msg);
    _ = ra8_board_led_on(k_ra8_board_led_red);
    asm volatile ("bkpt #0");
    while (true) asm volatile ("wfi");
}

fn ezPrintHex(value: u32) void {
    var buf: [k_ez_hex_nibbles]u8 = undefined;
    for (0..k_ez_hex_nibbles) |i| {
        const shift: u5 = @intCast((k_ez_hex_nibbles - 1 - i) * 4);
        const nib: u8 = @intCast((value >> shift) & 0x0F);
        buf[i] = if (nib < 10) ('0' + nib) else ('A' + (nib - 10));
    }
    ezPrint(&buf);
}

fn ezPrintUint(value_in: u32) void {
    var buf: [k_ez_dec_ten]u8 = undefined;
    var n: usize = 0;
    var value = value_in;
    if (value == 0) {
        buf[0] = '0';
        n = 1;
    }
    while (value > 0 and n < k_ez_dec_ten) {
        buf[n] = @intCast('0' + (value % 10));
        value /= 10;
        n += 1;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        ezPrint(buf[n - 1 - i .. n - i]);
    }
}

fn ezBringupClocks() void {
    const cfg = Ra8BoardBringupCfg{
        .console_baud = k_ez_uart_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led3,
        .enable_interrupts = true,
    };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) ezPanicHalt("ereader-zoom: FAIL init\r\n");
}

fn ezBringupPanel() void {
    ra8_delay_ms(k_ez_settle_ms);
    if (ra8_sdramc_init() != k_ra8_ok) ezPanicHalt("ereader-zoom: FAIL init\r\n");
    if (display_init(&k_ez_display_cfg, &s_display) != k_ra8_ok) ezPanicHalt("ereader-zoom: FAIL init\r\n");
    const disp = s_display orelse ezPanicHalt("ereader-zoom: FAIL init\r\n");
    if (display_get_framebuffer(disp, &s_fb) != k_ra8_ok) ezPanicHalt("ereader-zoom: FAIL init\r\n");
    const surface = Ra8GfxSurface{
        .pixels = s_fb.pixels,
        .w = s_fb.width_px,
        .h = s_fb.height_px,
        .stride_bytes = s_fb.stride_bytes,
        .fmt = k_ra8_gfx_format_rgb565,
    };
    if (fw_gfx_init_surface(&surface) != k_ra8_ok) ezPanicHalt("ereader-zoom: FAIL init\r\n");
}

fn ezBringupTouch() void {
    const cfg = Ra8BoardTouchCfg{
        .max_points = k_ez_touch_max_points,
        .irq_pin = k_ra8_touch_irq_pin_unset,
    };
    _ = ra8_board_touch_open(&cfg);
}

fn ezFlush(plan: *const EzPresent) void {
    const disp = s_display orelse return;
    const rect = DisplayRect{
        .x = @intCast(plan.rect.x),
        .y = @intCast(plan.rect.y),
        .w = @intCast(plan.rect.w),
        .h = @intCast(plan.rect.h),
    };
    _ = display_flush(disp, rect, if (plan.quality) k_display_refresh_quality else k_display_refresh_fast);
}

fn ezRedraw() bool {
    if (ez_scene_render(&s_scene) != k_ra8_ok) return false;
    var plan = EzPresent{};
    if (ez_scene_present(&s_scene, &plan) != k_ra8_ok) return false;
    if (plan.present) ezFlush(&plan);
    return true;
}

fn ezPrintBanner(st: *const EzSelftest) void {
    ezPrint("ereader-zoom: page ");
    ezPrintUint(k_ez_page_w);
    ezPrint("x");
    ezPrintUint(k_ez_page_h);
    ezPrint(" tile ");
    ezPrintUint(k_ez_tile_edge);
    ezPrint(" cells ");
    ezPrintUint(k_ez_cells);
    ezPrint(" z1=");
    ezPrintHex(st.crc_1x);
    ezPrint(" pan=");
    ezPrintHex(st.crc_pan);
    ezPrint(" z2=");
    ezPrintHex(st.crc_2x);
    ezPrint(" lens=");
    ezPrintHex(st.crc_lens);
    ezPrint(" hit=");
    ezPrintUint(st.hits);
    ezPrint(" miss=");
    ezPrintUint(st.misses);
    ezPrint(" evict=");
    ezPrintUint(st.evictions);
    ezPrint(" warm=");
    ezPrintUint(st.warmed);
    ezPrint(" ok\r\n");
}

fn ezPollTouch(was_touching: *bool) void {
    var pt = Ra8TouchPoint{};
    var got: u8 = 0;
    if (ra8_touch_read(&pt, 1, &got) != k_ra8_ok) return;
    const touching = got > 0;
    if (touching and !was_touching.*) {
        if (ez_scene_tap(&s_scene, pt.x, pt.y, ra8_time_ms())) {
            _ = ezRedraw();
        }
    }
    was_touching.* = touching;
}

fn ezSetupScene() bool {
    @memset(&s_scene.raw, 0);
    const cfg = EzSceneCfg{
        .fb = &s_framebuffer,
        .fb_bytes = @sizeOf(@TypeOf(s_framebuffer)),
        .fb_w = k_ez_fb_w,
        .fb_h = k_ez_fb_h,
        .cell_mem = &s_cell_mem,
        .meta = &s_meta,
        .keys = &s_keys,
        .dims = &s_dims,
        .buckets = &s_buckets,
        .row = &s_row,
        .strip = &s_strip,
        .@"packed" = &s_packed,
    };
    return ez_scene_init(&s_scene, &cfg) == k_ra8_ok;
}

pub fn main() void {
    ezBringupClocks();
    ezPrint("ereader-zoom: boot\r\n");
    ezBringupPanel();
    ezBringupTouch();
    if (!ezSetupScene()) ezPanicHalt("ereader-zoom: FAIL scene\r\n");

    var st = EzSelftest{};
    if (ez_scene_selftest(&s_scene, &st) != k_ra8_ok) ezPanicHalt("ereader-zoom: FAIL render\r\n");
    const final_plan = EzPresent{
        .rect = ez_content_rect(k_ez_fb_w, k_ez_fb_h),
        .quality = true,
        .present = true,
    };
    ezFlush(&final_plan);
    ezPrintBanner(&st);

    var was_touching = false;
    var ticks: u32 = 0;
    while (true) {
        ezPollTouch(&was_touching);
        if (ez_scene_tick(&s_scene, ra8_time_ms())) {
            _ = ezRedraw();
        }
        if ((ticks % k_ez_led_every) == 0) {
            _ = ra8_board_led_toggle(k_ra8_board_led_blue);
        }
        ticks += 1;
        ra8_delay_ms(k_ez_frame_ms);
    }
}
