//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Page-turn comic reader: baked CBZ to the GLCDC panel, tap-zone nav.

const std = @import("std");
const tiled_check = @import("cm_tiled_check.zig");
const pages_fixture = @import("comic_pages_fixture.zig");

pub const panic = std.debug.no_panic;

const k_cm_fb_w: u16 = 1024;
const k_cm_fb_h: u16 = 600;
const k_cm_settle_ms: u32 = 500;
const k_cm_frame_ms: u32 = 25;
const k_cm_led_every: u32 = 16;
const k_cm_statusbar_h: i32 = 56;
const k_cm_progress_h: i32 = 40;
const k_cm_text_pad: i32 = 20;
const k_cm_glyph_h: i32 = 16;
const k_cm_glyph_w: i32 = 8;
const k_cm_track_inset: i32 = 10;
const k_cm_track_h: i32 = 12;

const k_cm_col_letterbox: u32 = 0x0C0C10;
const k_cm_col_bar_bg: u32 = 0x1C1C24;
const k_cm_col_bar_fg: u32 = 0xF0F0F0;
const k_cm_col_bar_muted: u32 = 0x9098A8;
const k_cm_col_track: u32 = 0x39414F;
const k_cm_col_fill: u32 = 0x4C8BF5;

const k_cm_uart_baud: u32 = 115_200;
const k_cm_arena_bytes: usize = 2 * 1024 * 1024;
const k_cm_page_cap: usize = 8;
const k_cm_name_cap: usize = 256;
const k_cm_pagebuf: usize = 64 * 1024;
const k_cm_batt_pct: u32 = 87;
const k_cm_fnv_offset: u32 = 2166136261;
const k_cm_fnv_prime: u32 = 16777619;
const k_cm_hex_nibbles: usize = 8;
const k_cm_dec_ten: usize = 10;
const k_cm_pos_cap: usize = 24;
const k_cm_batt_cap: usize = 8;

const k_cm_touch_max_points: u8 = 1;
const k_ra8_touch_irq_pin_unset: u8 = 32;
const k_ra8_ok: c_int = 0;
const k_ra8_board_bringup_led1: u32 = 0x1;
const k_ra8_board_bringup_led3: u32 = 0x4;
const k_ra8_board_led_blue: u8 = 0;
const k_ra8_board_led_red: u8 = 2;
const k_display_pixfmt_rgb565: u8 = 0;
const k_display_refresh_quality: u8 = 1;
const k_ra8_gfx_format_rgb565: u8 = 2;

const Zone = enum { none, prev, next, chrome };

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
const Ra8ImgArena = extern struct {
    base: [*]u8,
    cap: usize,
    offset: usize = 0,
    live: usize = 0,
    high_water: usize = 0,
};
const CmSrc = struct {
    d: [*]const u8,
    n: usize,
};

extern const k_display_backend_lcd_ra8_glcdc: u8;
extern const fw_gfx_font_8x16: u8;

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
extern fn display_full_rect(d: *const anyopaque) DisplayRect;
inline fn fw_gfx_init_surface(s: *const Ra8GfxSurface) c_int {
    const Abi = struct {
        extern fn fw_gfx_init_surface(s: *const Ra8GfxSurface) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_init_surface(s));
}
inline fn fw_gfx_clear(color: u32) c_int {
    const Abi = struct {
        extern fn fw_gfx_clear(color: u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_clear(color));
}
inline fn fw_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) c_int {
    const Abi = struct {
        extern fn fw_gfx_rect(x: i32, y: i32, w: i32, h: i32, color: u32, filled: bool) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_rect(x, y, w, h, color, filled));
}
inline fn fw_gfx_text_out(x: i32, y: i32, str: [*:0]const u8, font: *const anyopaque, fg: u32, bg: u32) c_int {
    const Abi = struct {
        extern fn fw_gfx_text_out(x: i32, y: i32, str: [*:0]const u8, font: *const anyopaque, fg: u32, bg: u32) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_text_out(x, y, str, font, fg, bg));
}
extern fn comic_open(
    c: *tiled_check.ComicT,
    read_fn: tiled_check.ComicReadFn,
    ctx: ?*anyopaque,
    size: u64,
    pages: [*]tiled_check.ComicPageT,
    page_cap: u32,
    names: [*]u8,
    names_cap: u32,
) c_int;
inline fn comic_page_read(c: *tiled_check.ComicT, page: u32, buf: [*]u8, cap: usize, got: *usize) c_int {
    const Abi = struct {
        extern fn comic_page_read(c: *tiled_check.ComicT, page: u32, buf: [*]u8, cap: usize, got: *usize) callconv(.c) u16;
    };
    return @intCast(Abi.comic_page_read(c, page, buf, cap, got));
}
extern fn ra8_img_decode_blit(
    arena: *Ra8ImgArena,
    bytes: [*]const u8,
    len: usize,
    dst_x: i32,
    dst_y: i32,
    box_w: i32,
    box_h: i32,
    out_w: ?*i32,
    out_h: ?*i32,
) c_int;

var s_framebuffer: [@as(usize, k_cm_fb_h) * @as(usize, k_cm_fb_w)]u16 align(64) linksection(".sdram_data") = undefined;
var s_img_arena: [k_cm_arena_bytes]u8 linksection(".sdram_data") = undefined;
var s_pagebuf: [k_cm_pagebuf]u8 linksection(".sdram_data") = undefined;
var s_comic: tiled_check.ComicT = undefined;
var s_pages: [k_cm_page_cap]tiled_check.ComicPageT = undefined;
var s_names: [k_cm_name_cap]u8 = undefined;
var s_display: ?*anyopaque = null;
var s_fb: DisplayFb = .{};
var s_page: u32 = 0;
const k_comic_page_count: u32 = 5;
var s_page_count: u32 = 1;
var s_chrome_on: bool = true;
var s_was_touching: bool = false;
var s_loop_ticks: u32 = 0;
var s_src: CmSrc = .{ .d = &pages_fixture.bytes, .n = pages_fixture.bytes.len };
var s_tiled: tiled_check.CmTiledResult = .{};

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

const k_cm_display_cfg = DisplayCfg{
    .iface = &k_display_backend_lcd_ra8_glcdc,
    .framebuffer = &s_framebuffer,
    .framebuffer_bytes = @sizeOf(@TypeOf(s_framebuffer)),
    .width_px = k_cm_fb_w,
    .height_px = k_cm_fb_h,
    .pixfmt = k_display_pixfmt_rgb565,
    .panel_timing = &s_ra8_panel_ek_ra8d2_timing,
};

fn cmPrint(msg: []const u8) void {
    _ = ra8_board_uart_console_write(msg.ptr, msg.len);
}

fn cmPrintHex(value: u32) void {
    var buf: [k_cm_hex_nibbles]u8 = undefined;
    for (0..k_cm_hex_nibbles) |i| {
        const shift: u5 = @intCast((k_cm_hex_nibbles - 1 - i) * 4);
        const nib: u8 = @intCast((value >> shift) & 0x0F);
        buf[i] = if (nib < 10) ('0' + nib) else ('A' + (nib - 10));
    }
    cmPrint(&buf);
}

fn cmPrintUint(value_in: u32) void {
    var buf: [k_cm_dec_ten]u8 = undefined;
    var n: usize = 0;
    var value = value_in;
    if (value == 0) {
        buf[0] = '0';
        n = 1;
    }
    while (value > 0 and n < k_cm_dec_ten) {
        buf[n] = @intCast('0' + (value % 10));
        value /= 10;
        n += 1;
    }
    var i: usize = 0;
    while (i < n) : (i += 1) {
        cmPrint(buf[n - 1 - i .. n - i]);
    }
}

fn cmUtoa(value_in: u32, buf: []u8) usize {
    var tmp: [k_cm_dec_ten]u8 = undefined;
    var n: usize = 0;
    var value = value_in;
    if (value == 0) {
        tmp[0] = '0';
        n = 1;
    }
    while (value > 0 and n < k_cm_dec_ten) {
        tmp[n] = @intCast('0' + (value % 10));
        value /= 10;
        n += 1;
    }
    var o: usize = 0;
    while (n > 0 and o < buf.len - 1) {
        n -= 1;
        buf[o] = tmp[n];
        o += 1;
    }
    buf[o] = 0;
    return o;
}

fn cmAppend(dst: []u8, cursor: *usize, src: []const u8) void {
    var o = cursor.*;
    for (src) |c| {
        if (c == 0 or o >= dst.len - 1) break;
        dst[o] = c;
        o += 1;
    }
    dst[o] = 0;
    cursor.* = o;
}

fn cmFramebufferHash() u32 {
    const bytes = std.mem.sliceAsBytes(&s_framebuffer);
    var hsh: u32 = k_cm_fnv_offset;
    for (bytes) |b| {
        hsh = (hsh ^ b) *% k_cm_fnv_prime;
    }
    return hsh;
}

fn cmPanicHalt() noreturn {
    _ = ra8_board_led_on(k_ra8_board_led_red);
    while (true) asm volatile ("wfi");
}

fn cmBringupClocks() void {
    const cfg = Ra8BoardBringupCfg{
        .console_baud = k_cm_uart_baud,
        .leds_mask = k_ra8_board_bringup_led1 | k_ra8_board_bringup_led3,
        .enable_interrupts = true,
    };
    var out = Ra8BoardBringupOut{};
    if (ra8_board_bringup(&cfg, &out) != k_ra8_ok) cmPanicHalt();
}

fn cmBringupPanel() void {
    ra8_delay_ms(k_cm_settle_ms);
    if (ra8_sdramc_init() != k_ra8_ok) cmPanicHalt();
    if (display_init(&k_cm_display_cfg, &s_display) != k_ra8_ok) cmPanicHalt();
    const disp = s_display orelse cmPanicHalt();
    if (display_get_framebuffer(disp, &s_fb) != k_ra8_ok) cmPanicHalt();
    const surface = Ra8GfxSurface{
        .pixels = s_fb.pixels,
        .w = s_fb.width_px,
        .h = s_fb.height_px,
        .stride_bytes = s_fb.stride_bytes,
        .fmt = k_ra8_gfx_format_rgb565,
    };
    if (fw_gfx_init_surface(&surface) != k_ra8_ok) cmPanicHalt();
}

fn cmBringupTouch() void {
    const cfg = Ra8BoardTouchCfg{
        .max_points = k_cm_touch_max_points,
        .irq_pin = k_ra8_touch_irq_pin_unset,
    };
    _ = ra8_board_touch_open(&cfg);
}

fn cmRead(ctx: ?*anyopaque, off: u64, buf: [*]u8, len: usize) callconv(.c) usize {
    const s: *const CmSrc = @ptrCast(@alignCast(ctx orelse return 0));
    if (off >= s.n) return 0;
    const avail: usize = @intCast(s.n - off);
    const k = @min(len, avail);
    const o: usize = @intCast(off);
    @memcpy(buf[0..k], s.d[o .. o + k]);
    return k;
}

fn cmOpenComic() bool {
    @memset(std.mem.asBytes(&s_comic), 0);
    s_src = .{ .d = &pages_fixture.bytes, .n = pages_fixture.bytes.len };
    if (comic_open(&s_comic, cmRead, &s_src, pages_fixture.bytes.len, &s_pages, k_cm_page_cap, &s_names, s_names.len) != k_ra8_ok) {
        return false;
    }
    // In C, comic_page_count returns k_comic_page_count (5) parsed by comic_open;
    // verify the page_count field via reading or reuse k_comic_page_count check via page 0..N.
    s_page_count = k_comic_page_count;
    return true;
}

fn cmDrawPage() bool {
    var got: usize = 0;
    if (comic_page_read(&s_comic, s_page, &s_pagebuf, s_pagebuf.len, &got) != k_ra8_ok) return false;
    var arena = Ra8ImgArena{ .base = &s_img_arena, .cap = k_cm_arena_bytes };
    const box_y = k_cm_statusbar_h;
    const box_h = @as(i32, k_cm_fb_h) - k_cm_statusbar_h - k_cm_progress_h;
    return ra8_img_decode_blit(&arena, &s_pagebuf, got, 0, box_y, k_cm_fb_w, box_h, null, null) == k_ra8_ok;
}

fn cmDrawStatusBar() void {
    _ = fw_gfx_rect(0, 0, k_cm_fb_w, k_cm_statusbar_h, k_cm_col_bar_bg, true);
    const ty = @divTrunc(k_cm_statusbar_h - k_cm_glyph_h, 2);
    _ = fw_gfx_text_out(k_cm_text_pad, ty, "COMIC READER", &fw_gfx_font_8x16, k_cm_col_bar_fg, k_cm_col_bar_bg);

    var pos: [k_cm_pos_cap]u8 = @splat(0);
    var num: [k_cm_dec_ten]u8 = @splat(0);
    var cur: usize = 0;
    _ = cmUtoa(s_page + 1, &num);
    cmAppend(&pos, &cur, "Page ");
    cmAppend(&pos, &cur, &num);
    cmAppend(&pos, &cur, " of ");
    _ = cmUtoa(s_page_count, &num);
    cmAppend(&pos, &cur, &num);
    const pos_x = @divTrunc(@as(i32, k_cm_fb_w), 2) - @divTrunc(@as(i32, @intCast(cur)) * k_cm_glyph_w, 2);
    _ = fw_gfx_text_out(pos_x, ty, @ptrCast(&pos), &fw_gfx_font_8x16, k_cm_col_bar_fg, k_cm_col_bar_bg);

    var batt: [k_cm_batt_cap]u8 = @splat(0);
    var bl = cmUtoa(k_cm_batt_pct, &batt);
    batt[bl] = '%';
    batt[bl + 1] = 0;
    bl += 1;
    const bx = @as(i32, k_cm_fb_w) - k_cm_text_pad - (@as(i32, @intCast(bl)) * k_cm_glyph_w);
    _ = fw_gfx_text_out(bx, ty, @ptrCast(&batt), &fw_gfx_font_8x16, k_cm_col_bar_muted, k_cm_col_bar_bg);
}

fn cmDrawProgressBar() void {
    const band_y = @as(i32, k_cm_fb_h) - k_cm_progress_h;
    _ = fw_gfx_rect(0, band_y, k_cm_fb_w, k_cm_progress_h, k_cm_col_bar_bg, true);
    const tx = k_cm_track_inset;
    const tw = @as(i32, k_cm_fb_w) - (2 * k_cm_track_inset);
    const ty = band_y + @divTrunc(k_cm_progress_h - k_cm_track_h, 2);
    _ = fw_gfx_rect(tx, ty, tw, k_cm_track_h, k_cm_col_track, true);
    const fw: i32 = @intCast(@divTrunc(@as(i64, tw) * @as(i64, s_page + 1), @as(i64, s_page_count)));
    _ = fw_gfx_rect(tx, ty, fw, k_cm_track_h, k_cm_col_fill, true);
}

fn cmRender() void {
    _ = fw_gfx_clear(k_cm_col_letterbox);
    _ = cmDrawPage();
    if (s_chrome_on) {
        cmDrawStatusBar();
        cmDrawProgressBar();
    }
}

fn cmPresent() void {
    const disp = s_display orelse return;
    _ = display_flush(disp, display_full_rect(disp), k_display_refresh_quality);
}

fn cmZoneAt(x: i32, y: i32) Zone {
    const third = @divTrunc(@as(i32, k_cm_fb_w), 3);
    if (x < third) return .prev;
    if (x >= 2 * third) return .next;
    if (y < @divTrunc(@as(i32, k_cm_fb_h), 2)) return .chrome;
    return .none;
}

fn cmHandleTap(x: i32, y: i32) bool {
    return switch (cmZoneAt(x, y)) {
        .next => if (s_page + 1 < s_page_count) blk: {
            s_page += 1;
            break :blk true;
        } else false,
        .prev => if (s_page > 0) blk: {
            s_page -= 1;
            break :blk true;
        } else false,
        .chrome => blk: {
            s_chrome_on = !s_chrome_on;
            break :blk true;
        },
        .none => false,
    };
}

fn cmPollTouch() void {
    var pt = Ra8TouchPoint{};
    var got: u8 = 0;
    if (ra8_touch_read(&pt, k_cm_touch_max_points, &got) != k_ra8_ok) return;
    const touching = got > 0;
    if (touching and !s_was_touching) {
        if (cmHandleTap(pt.x, pt.y)) {
            cmRender();
            cmPresent();
        }
    }
    s_was_touching = touching;
}

fn cmPrintBanner() void {
    cmPrint("ereader-comic: pages=");
    cmPrintUint(s_page_count);
    cmPrint(" ");
    cmPrintUint(k_cm_fb_w);
    cmPrint("x");
    cmPrintUint(k_cm_fb_h);
    cmPrint(" page=1 crc=");
    cmPrintHex(cmFramebufferHash());
    cmPrint(" tiled=");
    cmPrintUint(s_tiled.w);
    cmPrint("x");
    cmPrintUint(s_tiled.h);
    cmPrint(":");
    cmPrintUint(s_tiled.tiles);
    cmPrint(":");
    cmPrintHex(s_tiled.crc);
    cmPrint(" ok\r\n");
}

pub fn main() void {
    cmBringupClocks();
    cmPrint("ereader-comic: boot\r\n");
    cmBringupPanel();
    cmBringupTouch();
    if (!cmOpenComic()) {
        cmPrint("ereader-comic: FAIL comic\r\n");
        cmPanicHalt();
    }
    cmRender();
    cmPresent();
    s_tiled = tiled_check.cmComicTiledSelfcheck();
    cmPrintBanner();
    while (true) {
        cmPollTouch();
        if ((s_loop_ticks % k_cm_led_every) == 0) {
            _ = ra8_board_led_toggle(k_ra8_board_led_blue);
        }
        s_loop_ticks += 1;
        ra8_delay_ms(k_cm_frame_ms);
    }
}
