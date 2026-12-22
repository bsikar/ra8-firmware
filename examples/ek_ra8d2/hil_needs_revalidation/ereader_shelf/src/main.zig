//! SPDX-License-Identifier: MIT
//! Copyright (c) 2026 Brighton Sikarskie
//!
//! Hybrid baked + SD e-reader: shelf, cover, TOC, full reader + CBZ/CBR comics.
//! [Ring 6 / App] {World: NS}

const sh = @import("sh_types.zig");
const util = @import("sh_util.zig");
const sd = @import("sh_sd.zig");
const book = @import("sh_book.zig");
const shelf = @import("sh_shelf.zig");
const cover = @import("sh_cover.zig");
const toc = @import("sh_toc.zig");
const reader = @import("sh_reader.zig");
const comic = @import("sh_comic.zig");

const k_sh_thirds: i32 = 3;
const k_sh_demo_steps: u32 = 8;
const k_sh_demo_period: u32 = 30;
const k_sh_idle_dim_ms: u32 = 30000;
const k_sh_fnv_offset: u32 = 2166136261;
const k_sh_fnv_prime: u32 = 16777619;
const k_sh_hex_digits: usize = 8;
const k_sh_nib_bits: u5 = 4;
const k_sh_nib_mask: u32 = 0xF;

const s_ra8_panel_ek_ra8d2_timing: sh.Ra8GlcdcTiming = .{
    .h_active = 1024,
    .h_front = 160,
    .h_back = 160,
    .h_sync = 4,
    .v_active = 600,
    .v_front = 12,
    .v_back = 23,
    .v_sync = 3,
};

extern const k_display_backend_lcd_ra8_glcdc: anyopaque;

const k_sh_display_cfg: sh.DisplayCfg = .{
    .iface = &k_display_backend_lcd_ra8_glcdc,
    .framebuffer = &sh.s_framebuffer,
    .framebuffer_bytes = @sizeOf(@TypeOf(sh.s_framebuffer)),
    .width_px = @intCast(sh.k_sh_fb_w),
    .height_px = @intCast(sh.k_sh_fb_h),
    .pixfmt = sh.k_display_pixfmt_rgb565,
    .panel_timing = &s_ra8_panel_ek_ra8d2_timing,
};

var s_display: ?*anyopaque = null;
const k_msg_fail = "ereader-shelf: FAIL init\r\n";

extern const k_library_count: u16;
extern const k_library: [sh.k_sh_max_books]sh.LibraryBook;

extern fn ra8_board_uart_console_write(buf: [*]const u8, len: usize) callconv(.c) u32;
extern fn ra8_board_bringup(cfg: *const sh.Ra8BoardBringupCfg, out: *sh.Ra8BoardBringupOut) callconv(.c) u32;
extern fn ra8_isr_globals_enable() callconv(.c) void;
inline fn ra8_sdramc_init() u32 {
    const Abi = struct {
        extern fn ra8_sdramc_init() callconv(.c) u16;
    };
    return @intCast(Abi.ra8_sdramc_init());
}
inline fn display_init(cfg: *const sh.DisplayCfg, out_handle: *?*anyopaque) u32 {
    const Abi = struct {
        extern fn display_init(cfg: *const sh.DisplayCfg, out_handle: *?*anyopaque) callconv(.c) u16;
    };
    return @intCast(Abi.display_init(cfg, out_handle));
}
inline fn display_get_framebuffer(handle: *anyopaque, out_fb: *sh.DisplayFb) u32 {
    const Abi = struct {
        extern fn display_get_framebuffer(handle: *anyopaque, out_fb: *sh.DisplayFb) callconv(.c) u16;
    };
    return @intCast(Abi.display_get_framebuffer(handle, out_fb));
}
const Ra8GfxSurface = extern struct {
    pixels: ?*anyopaque = null,
    w: u16 = 0,
    h: u16 = 0,
    stride_bytes: u32 = 0,
    fmt: u8 = 0,
};
inline fn fw_gfx_init_surface(s: *const Ra8GfxSurface) u32 {
    const Abi = struct {
        extern fn fw_gfx_init_surface(s: *const Ra8GfxSurface) callconv(.c) u16;
    };
    return @intCast(Abi.fw_gfx_init_surface(s));
}
fn display_bind_gfx(fb: *const sh.DisplayFb) u32 {
    const px = fb.pixels orelse return sh.k_ra8_err_null_ptr;
    const gfx_fmt: u8 = switch (fb.pixfmt) {
        0 => 2, // k_display_pixfmt_rgb565 -> k_ra8_gfx_format_rgb565
        1 => 3, // k_display_pixfmt_rgb888 -> k_ra8_gfx_format_rgb888
        2, 3 => return 0x107,
        else => return sh.k_ra8_err_invalid_arg,
    };
    const surface = Ra8GfxSurface{
        .pixels = px,
        .w = fb.width_px,
        .h = fb.height_px,
        .stride_bytes = fb.stride_bytes,
        .fmt = gfx_fmt,
    };
    return fw_gfx_init_surface(&surface);
}
inline fn display_flush(handle: *anyopaque, rect: sh.DisplayRect, mode: u8) u32 {
    const Abi = struct {
        extern fn display_flush(handle: *anyopaque, rect: sh.DisplayRect, mode: u8) callconv(.c) u16;
    };
    return @intCast(Abi.display_flush(handle, rect, mode));
}
inline fn ra8_wdt_init(cfg: *const sh.Ra8WdtCfg) u32 {
    const Abi = struct {
        extern fn ra8_wdt_init(cfg: *const sh.Ra8WdtCfg) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_wdt_init(cfg));
}
inline fn ra8_wdt_refresh_for(wdt: u8) u32 {
    const Abi = struct {
        extern fn ra8_wdt_refresh_for(wdt: u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_wdt_refresh_for(wdt));
}
extern fn ra8_board_touch_open(cfg: *const sh.Ra8BoardTouchCfg) callconv(.c) u32;
extern fn ra8_board_sw_init(sw: u8) callconv(.c) u32;
extern fn ra8_board_sw_read(sw: u8, out_state: *u8) callconv(.c) u32;
inline fn ra8_touch_read(pts: [*]sh.Ra8TouchPoint, max_pts: u8, out_got: *u8) u32 {
    const Abi = struct {
        extern fn ra8_touch_read(pts: [*]sh.Ra8TouchPoint, max_pts: u8, out_got: *u8) callconv(.c) u16;
    };
    return @intCast(Abi.ra8_touch_read(pts, max_pts, out_got));
}
extern fn ra8_board_backlight_set(on: bool) callconv(.c) u32;
inline fn display_backlight_init(dev: *sh.DisplayBacklight, cfg: *const sh.DisplayBacklightCfg) u32 {
    const Abi = struct {
        extern fn display_backlight_init(dev: *sh.DisplayBacklight, cfg: *const sh.DisplayBacklightCfg) callconv(.c) u16;
    };
    return @intCast(Abi.display_backlight_init(dev, cfg));
}
inline fn display_backlight_set_brightness(dev: *sh.DisplayBacklight, pct: u8) u32 {
    const Abi = struct {
        extern fn display_backlight_set_brightness(dev: *sh.DisplayBacklight, pct: u8) callconv(.c) u16;
    };
    return @intCast(Abi.display_backlight_set_brightness(dev, pct));
}
inline fn display_backlight_policy_init(pol: *sh.DisplayBacklightPolicy, cfg: *const sh.DisplayBacklightPolicyCfg, now_ms: u32) u32 {
    const Abi = struct {
        extern fn display_backlight_policy_init(pol: *sh.DisplayBacklightPolicy, cfg: *const sh.DisplayBacklightPolicyCfg, now_ms: u32) callconv(.c) u16;
    };
    return @intCast(Abi.display_backlight_policy_init(pol, cfg, now_ms));
}
inline fn display_backlight_policy_activity(pol: *sh.DisplayBacklightPolicy, now_ms: u32, out_dec: *sh.DisplayBacklightPolicyDecision) u32 {
    const Abi = struct {
        extern fn display_backlight_policy_activity(pol: *sh.DisplayBacklightPolicy, now_ms: u32, out_dec: *sh.DisplayBacklightPolicyDecision) callconv(.c) u16;
    };
    return @intCast(Abi.display_backlight_policy_activity(pol, now_ms, out_dec));
}
inline fn display_backlight_policy_step(pol: *sh.DisplayBacklightPolicy, now_ms: u32, out_dec: *sh.DisplayBacklightPolicyDecision) u32 {
    const Abi = struct {
        extern fn display_backlight_policy_step(pol: *sh.DisplayBacklightPolicy, now_ms: u32, out_dec: *sh.DisplayBacklightPolicyDecision) callconv(.c) u16;
    };
    return @intCast(Abi.display_backlight_policy_step(pol, now_ms, out_dec));
}
inline fn display_backlight_apply_decision(dev: *sh.DisplayBacklight, dec: *const sh.DisplayBacklightPolicyDecision) u32 {
    const Abi = struct {
        extern fn display_backlight_apply_decision(dev: *sh.DisplayBacklight, dec: *const sh.DisplayBacklightPolicyDecision) callconv(.c) u16;
    };
    return @intCast(Abi.display_backlight_apply_decision(dev, dec));
}

fn shPrint(msg: [*]const u8, len: u32) void {
    _ = ra8_board_uart_console_write(msg, len);
}

fn shFbHash() u32 {
    var h: u32 = k_sh_fnv_offset;
    const p: [*]const u8 = @ptrCast(&sh.s_framebuffer);
    const bytes: usize = @sizeOf(@TypeOf(sh.s_framebuffer));
    for (0..bytes) |i| {
        h = (h ^ p[i]) *% k_sh_fnv_prime;
    }
    return h;
}

fn shPrintBanner(cbz: *const sh.ShComicProbe, cbr: *const sh.ShComicProbe, rtl_ok: bool) void {
    var b: [sh.k_sh_linebuf]u8 = @splat(0);
    var p: usize = 0;
    const pre = "ereader-shelf: books=";
    for (pre) |c| {
        b[p] = c;
        p += 1;
    }
    p = util.shFmtUint(&b, p, sh.g_sh.book_count);
    const mid = " sd=";
    for (mid) |c| {
        b[p] = c;
        p += 1;
    }
    p = util.shFmtUint(&b, p, if (sh.g_sh.sd_ready) 1 else 0);
    const fbp = " fb=";
    for (fbp) |c| {
        b[p] = c;
        p += 1;
    }
    const h = shFbHash();
    for (0..k_sh_hex_digits) |d| {
        const shift: u5 = @intCast((k_sh_hex_digits - 1 - d) * k_sh_nib_bits);
        const nib: u8 = @intCast((h >> shift) & k_sh_nib_mask);
        b[p] = if (nib < sh.k_sh_dec_base) '0' + nib else 'A' + (nib - @as(u8, @intCast(sh.k_sh_dec_base)));
        p += 1;
    }
    comic.shComicAppendBanner(&b, &p, cbz, cbr, rtl_ok);
    const end_str = " ok\r\n";
    for (end_str) |c| {
        b[p] = c;
        p += 1;
    }
    shPrint(&b, @intCast(p));
}

fn shPanicHalt() noreturn {
    shPrint(k_msg_fail.ptr, k_msg_fail.len);
    asm volatile ("bkpt #0");
    while (true) {
        asm volatile ("wfi");
    }
}

fn shSeedBaked() void {
    sh.g_sh.book_count = 0;
    const total = k_library_count;
    var i: u16 = 0;
    while (i < total and sh.g_sh.book_count < sh.k_sh_max_books) : (i += 1) {
        const lb = &k_library[i];
        const e = &sh.g_sh.entry[sh.g_sh.book_count];
        e.from_sd = false;
        e.blob = lb.blob;
        e.blob_len = lb.len;
        e.thumb = lb.thumb;
        e.thumb_len = lb.thumb_len;
        e.thumb_w = lb.thumb_w;
        e.thumb_h = lb.thumb_h;
        sh.cStrCopy(&e.title, lb.title);
        sh.cStrCopy(&e.author, lb.author);
        sh.g_sh.book_count += 1;
    }
}

fn shCenterX(s: [*:0]const u8) i32 {
    const slen: i32 = @intCast(sh.cStrLen(s));
    return @divTrunc(@as(i32, @intCast(sh.k_sh_fb_w)) - (slen * @as(i32, @intCast(sh.k_sh_glyph_w))), 2);
}

fn shLoadingOverlay(name: [*:0]const u8) void {
    _ = sh.fw_gfx_clear(sh.k_sh_col_bg);
    const my: i32 = @divTrunc(@as(i32, @intCast(sh.k_sh_fb_h)), 2) - @as(i32, @intCast(sh.k_sh_glyph_h));
    _ = sh.fw_gfx_text_out(shCenterX("Loading from SD card..."), my, "Loading from SD card...", &sh.fw_gfx_font_8x16, sh.k_sh_col_card, sh.k_sh_col_bg);
    _ = sh.fw_gfx_text_out(shCenterX(name), my + @as(i32, @intCast(sh.k_sh_line_h)), name, &sh.fw_gfx_font_8x16, sh.k_sh_col_sub, sh.k_sh_col_bg);
    const full: sh.DisplayRect = .{ .x = 0, .y = 0, .w = @intCast(sh.k_sh_fb_w), .h = @intCast(sh.k_sh_fb_h) };
    if (s_display) |d| {
        _ = display_flush(d, full, sh.k_display_refresh_quality);
    }
}

fn shSelectBook(idx: u16) bool {
    if (sh.g_sh.entry[idx].from_sd) {
        shLoadingOverlay(@ptrCast(&sh.g_sh.entry[idx].title));
    }
    if (!book.shBookOpen(idx)) return false;
    sh.g_sh.selected = idx;
    sh.g_sh.toc_scroll = 0;
    const f = sh.g_sh.open_fmt;
    sh.g_sh.screen = if (f == .cbz or f == .cbr or f == .cbt) .comic else .cover;
    return true;
}

fn shEdgeDir(x: i32) i32 {
    const third: i32 = @divTrunc(@as(i32, @intCast(sh.k_sh_fb_w)), k_sh_thirds);
    if (x < third) return -1;
    if (x >= @as(i32, @intCast(sh.k_sh_fb_w)) - third) return 1;
    return 0;
}

fn shStartReading() void {
    reader.shReaderLoadChapter(reader.shReaderFirstContent());
    sh.g_sh.screen = .reader;
}

fn shTapCoverCoords(x: i32, y: i32, header: bool) bool {
    if (header) {
        sh.g_sh.screen = .shelf;
        return true;
    }
    const act = cover.shCoverAction(x, y);
    if (act == .read) {
        shStartReading();
        return true;
    }
    if (act == .toc) {
        sh.g_sh.screen = .toc;
        return true;
    }
    return false;
}

fn shTapToc(x: i32, y: i32, header: bool) bool {
    if (header) {
        sh.g_sh.screen = .cover;
        return true;
    }
    const ci = toc.shTocHit(x, y);
    if (ci < 0) return false;
    reader.shReaderLoadChapter(@intCast(ci));
    sh.g_sh.screen = .reader;
    return true;
}

fn shTapReader(x: i32, _: i32, header: bool) bool {
    if (header) {
        sh.g_sh.screen = .toc;
        return true;
    }
    const dir = shEdgeDir(x);
    return dir != 0 and reader.shReaderTurn(dir);
}

fn shHandleTap(x: i32, y: i32) bool {
    const header = y < @as(i32, @intCast(sh.k_sh_bar_h));
    switch (sh.g_sh.screen) {
        .cover => return shTapCoverCoords(x, y, header),
        .toc => return shTapToc(x, y, header),
        .reader => return shTapReader(x, y, header),
        .comic => return comic.shComicTap(x, header),
        .shelf => {
            const card = shelf.shShelfHit(x, y);
            return card >= 0 and shSelectBook(@intCast(card));
        },
    }
}

fn shLoupeHeld(x: i32, y: i32, out_lens_only: *bool) bool {
    if (sh.g_sh.loupe_active) {
        var cx = sh.g_sh.loupe_cx;
        var cy = sh.g_sh.loupe_cy;
        if (cover.shCoverLoupeMap(x, y, &cx, &cy)) {
            sh.g_sh.loupe_cx = cx;
            sh.g_sh.loupe_cy = cy;
        }
        out_lens_only.* = true;
        return true;
    }
    if ((sh.ra8_time_ms() -% sh.g_sh.touch_down_ms) < sh.k_sh_loupe_hold_ms) return false;
    var cx: i32 = 0;
    var cy: i32 = 0;
    if (!cover.shCoverLoupeMap(sh.g_sh.touch_down_x, sh.g_sh.touch_down_y, &cx, &cy)) return false;
    sh.g_sh.loupe_active = true;
    sh.g_sh.loupe_cx = cx;
    sh.g_sh.loupe_cy = cy;
    return true;
}

fn shCoverGesture(down: bool, x: i32, y: i32, was_down: bool, out_lens_only: *bool) bool {
    out_lens_only.* = false;
    if (down and !was_down) {
        sh.g_sh.touch_down_ms = sh.ra8_time_ms();
        sh.g_sh.touch_down_x = x;
        sh.g_sh.touch_down_y = y;
        return false;
    }
    if (down) return shLoupeHeld(x, y, out_lens_only);
    if (was_down and sh.g_sh.loupe_active) {
        sh.g_sh.loupe_active = false;
        return true;
    }
    if (was_down) {
        return shTapCoverCoords(
            sh.g_sh.touch_down_x,
            sh.g_sh.touch_down_y,
            sh.g_sh.touch_down_y < @as(i32, @intCast(sh.k_sh_bar_h)),
        );
    }
    return false;
}

fn shHandleButton(is_sw2: bool) bool {
    switch (sh.g_sh.screen) {
        .shelf => {
            if (sh.g_sh.book_count == 0) return false;
            if (is_sw2) return shSelectBook(sh.g_sh.selected);
            sh.g_sh.selected = (sh.g_sh.selected + sh.g_sh.book_count - 1) % sh.g_sh.book_count;
            return true;
        },
        .cover => {
            if (is_sw2) {
                shStartReading();
                return true;
            }
            sh.g_sh.screen = .shelf;
            return true;
        },
        .toc => {
            toc.shTocScroll(if (is_sw2) 1 else -1);
            return true;
        },
        .comic => return comic.shComicTurn(if (is_sw2) 1 else -1),
        .reader => return reader.shReaderTurn(if (is_sw2) 1 else -1),
    }
}

fn shPresent() void {
    switch (sh.g_sh.screen) {
        .cover => {
            cover.shCoverRender();
            if (sh.g_sh.loupe_active) cover.shCoverLoupeRender();
        },
        .toc => toc.shTocRender(),
        .reader => reader.shReaderRender(),
        .comic => comic.shComicRender(),
        .shelf => shelf.shShelfRender(),
    }
    const full: sh.DisplayRect = .{ .x = 0, .y = 0, .w = @intCast(sh.k_sh_fb_w), .h = @intCast(sh.k_sh_fb_h) };
    if (s_display) |d| {
        _ = display_flush(d, full, sh.k_display_refresh_quality);
    }
    if (sh.g_sh.screen == .reader) {
        reader.shReaderPrefetchAdjacent();
    }
}

fn shPresentLoupe() void {
    cover.shCoverLoupeRender();
    const lens: sh.DisplayRect = .{
        .x = @intCast(@divTrunc(@as(i32, @intCast(sh.k_sh_fb_w - sh.k_sh_loupe_w)), 2)),
        .y = @intCast(@divTrunc(@as(i32, @intCast(sh.k_sh_fb_h - sh.k_sh_loupe_h)), 2)),
        .w = @intCast(sh.k_sh_loupe_w),
        .h = @intCast(sh.k_sh_loupe_h),
    };
    if (s_display) |d| {
        _ = display_flush(d, lens, sh.k_display_refresh_quality);
    }
}

fn shSetupOrHalt() void {
    const bringup_cfg: sh.Ra8BoardBringupCfg = .{ .console_baud = sh.k_sh_uart_baud };
    var bringup_out: sh.Ra8BoardBringupOut = .{};
    if (ra8_board_bringup(&bringup_cfg, &bringup_out) != sh.k_ra8_ok) shPanicHalt();
}

fn shPanelOrHalt() void {
    var fb: sh.DisplayFb = .{};
    if (ra8_sdramc_init() != sh.k_ra8_ok or
        display_init(&k_sh_display_cfg, &s_display) != sh.k_ra8_ok)
    {
        shPanicHalt();
    }
    const d = s_display orelse shPanicHalt();
    if (display_get_framebuffer(d, &fb) != sh.k_ra8_ok) shPanicHalt();
    if (display_bind_gfx(&fb) != sh.k_ra8_ok) shPanicHalt();
}

fn shWdtArmOrHalt() void {
    const cfg: sh.Ra8WdtCfg = .{
        .timeout = sh.k_ra8_wdt_timeout_16384,
        .clock_div = sh.k_ra8_wdt_clkdiv_8192,
        .window_start = sh.k_ra8_wdt_window_start_100,
        .window_end = sh.k_ra8_wdt_window_end_0,
        .on_expiry = sh.k_ra8_wdt_on_expiry_reset,
        .stop_in_sleep = sh.k_ra8_wdt_sleep_keep_count,
    };
    if (ra8_wdt_init(&cfg) != sh.k_ra8_ok) shPanicHalt();
}

fn shInputInit() void {
    const cfg: sh.Ra8BoardTouchCfg = .{
        .max_points = @intCast(sh.k_sh_poll_pts),
        .irq_pin = sh.k_ra8_touch_irq_pin_unset,
    };
    _ = ra8_board_touch_open(&cfg);
    _ = ra8_board_sw_init(sh.k_ra8_board_sw1);
    _ = ra8_board_sw_init(sh.k_ra8_board_sw2);
}

fn shPumpInput(prev_touch: *u8, prev1: *u8, prev2: *u8) bool {
    var changed = false;
    var acted = false;
    var lens_only = false;

    var pts: [sh.k_sh_poll_pts]sh.Ra8TouchPoint = @splat(.{});
    var got: u8 = 0;
    if (ra8_touch_read(&pts, @intCast(sh.k_sh_poll_pts), &got) == sh.k_ra8_ok) {
        const down = got > 0;
        const was_down = prev_touch.* > 0;
        if (sh.g_sh.screen == .cover) {
            const x: i32 = if (down) pts[0].x else sh.g_sh.touch_down_x;
            const y: i32 = if (down) pts[0].y else sh.g_sh.touch_down_y;
            changed = shCoverGesture(down, x, y, was_down, &lens_only);
            acted = down or was_down;
        } else if (down and !was_down) {
            acted = true;
            changed = shHandleTap(pts[0].x, pts[0].y);
        }
        prev_touch.* = got;
    }

    var s1: u8 = sh.k_ra8_board_sw_released;
    var s2: u8 = sh.k_ra8_board_sw_released;
    if (ra8_board_sw_read(sh.k_ra8_board_sw1, &s1) == sh.k_ra8_ok and
        s1 == sh.k_ra8_board_sw_pressed and prev1.* == sh.k_ra8_board_sw_released)
    {
        acted = true;
        changed = shHandleButton(false) or changed;
    }
    if (ra8_board_sw_read(sh.k_ra8_board_sw2, &s2) == sh.k_ra8_ok and
        s2 == sh.k_ra8_board_sw_pressed and prev2.* == sh.k_ra8_board_sw_released)
    {
        acted = true;
        changed = shHandleButton(true) or changed;
    }
    prev1.* = s1;
    prev2.* = s2;

    if (changed) {
        if (lens_only) shPresentLoupe() else shPresent();
    }
    return acted;
}

fn shDemoStep(step: u32) void {
    if (sh.g_sh.book_count == 0) return;
    switch (step % k_sh_demo_steps) {
        0 => _ = shSelectBook(0),
        1 => sh.g_sh.screen = .toc,
        2 => shStartReading(),
        3 => _ = reader.shReaderTurn(1),
        4 => _ = shSelectBook(@intCast(1 % sh.g_sh.book_count)),
        5 => sh.g_sh.screen = .toc,
        6 => _ = shSelectBook(@intCast(2 % sh.g_sh.book_count)),
        else => shStartReading(),
    }
}

fn shBacklightSetCb(_: ?*anyopaque, on: u8) callconv(.c) u32 {
    return ra8_board_backlight_set(on != 0);
}

fn shRun() noreturn {
    var sw1_boot: u8 = sh.k_ra8_board_sw_released;
    _ = ra8_board_sw_read(sh.k_ra8_board_sw1, &sw1_boot);
    var prev_touch: u8 = 0;
    var prev1: u8 = sw1_boot;
    var prev2: u8 = sh.k_ra8_board_sw_released;
    var demo = (sw1_boot == sh.k_ra8_board_sw_pressed);
    var demo_ticks: u32 = 0;
    var demo_step: u32 = 0;
    var bl_dev: sh.DisplayBacklight = .{};
    var bl_pol: sh.DisplayBacklightPolicy = .{};
    var bl_dec: sh.DisplayBacklightPolicyDecision = .{};
    const bl_cfg: sh.DisplayBacklightCfg = .{
        .mode = sh.k_display_backlight_mode_binary,
        .set_enable = shBacklightSetCb,
        .ctx = null,
    };
    const bl_pol_cfg: sh.DisplayBacklightPolicyCfg = .{
        .dim_after_ms = 0,
        .off_after_ms = k_sh_idle_dim_ms,
        .active_pct = sh.k_display_backlight_default_active_pct,
        .dimmed_pct = sh.k_display_backlight_default_active_pct,
        .supports_dim = 0,
    };
    _ = display_backlight_init(&bl_dev, &bl_cfg);
    _ = display_backlight_set_brightness(&bl_dev, sh.k_display_backlight_default_active_pct);
    _ = display_backlight_policy_init(&bl_pol, &bl_pol_cfg, sh.ra8_time_ms());
    shWdtArmOrHalt();

    while (true) {
        _ = ra8_wdt_refresh_for(sh.k_ra8_wdt0);
        const acted = shPumpInput(&prev_touch, &prev1, &prev2);
        if (acted) {
            demo = false;
        } else if (demo) {
            demo_ticks += 1;
            if (demo_ticks >= k_sh_demo_period) {
                demo_ticks = 0;
                shDemoStep(demo_step);
                demo_step += 1;
                shPresent();
            }
        }
        const now = sh.ra8_time_ms();
        if (acted or demo) {
            if (display_backlight_policy_activity(&bl_pol, now, &bl_dec) == sh.k_ra8_ok) {
                _ = display_backlight_apply_decision(&bl_dev, &bl_dec);
            }
        } else if (display_backlight_policy_step(&bl_pol, now, &bl_dec) == sh.k_ra8_ok) {
            _ = display_backlight_apply_decision(&bl_dev, &bl_dec);
        }
        _ = sh.ra8_delay_ms(sh.k_sh_poll_ms);
    }
}

pub fn main() void {
    book.comicOpenHook = comic.shComicOpen;
    book.comicCloseHook = comic.shComicClose;
    book.decodeCoverHook = shelf.shDecodeCover;

    shSetupOrHalt();
    ra8_isr_globals_enable();
    shPanelOrHalt();
    shInputInit();

    sh.g_sh.screen = .shelf;
    sh.g_sh.selected = 0;
    shSeedBaked();
    sh.g_sh.sd_ready = sd.shSdMount();
    if (sh.g_sh.sd_ready) {
        sd.shSdScan();
    }
    shelf.shShelfBuildThumbs();
    shPresent();

    var cbz: sh.ShComicProbe = .{};
    var cbr: sh.ShComicProbe = .{};
    var rtl_ok = false;
    comic.shComicSelfcheck(&cbz, &cbr, &rtl_ok);
    shPrintBanner(&cbz, &cbr, rtl_ok);

    shRun();
}
